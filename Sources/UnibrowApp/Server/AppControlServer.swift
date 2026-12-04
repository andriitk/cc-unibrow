import Darwin
import Foundation
import os
import UnibrowCore

/// The app's end of the `unibrow` command's socket (``AppControl``): one request per connection, answered by
/// `handler`, then closed. Like ``ApprovalServer`` it never takes a live socket (another running copy keeps it),
/// accepts only this user, and removes the socket file only if it is still the one it made.
///
/// All mutable state is confined to `queue`, hence `@unchecked Sendable`.
final class AppControlServer: @unchecked Sendable {
    /// Answers one request. `afterReply` of the answer runs on the main actor once the answer is on the wire (the
    /// app quits there).
    typealias Handler = @Sendable (AppControl.Request) async -> Reply

    struct Reply: Sendable {
        var response: AppControl.Response
        var afterReply: (@MainActor () -> Void)?

        init(_ response: AppControl.Response, afterReply: (@MainActor () -> Void)? = nil) {
            self.response = response
            self.afterReply = afterReply
        }
    }

    enum StartError: Error, Equatable, CustomStringConvertible {
        case alreadyOwned
        case socket(String)

        var description: String {
            switch self {
            case .alreadyOwned: "Another copy of Unibrow answers the unibrow command"
            case .socket(let reason): "The socket of the unibrow command could not open: \(reason)"
            }
        }
    }

    /// More connections at once are closed at once.
    static let maxConnections = 8
    /// A connection that has not sent its request by then is closed.
    static let requestTimeout: Duration = .seconds(5)

    let path: String
    private let handler: Handler
    private let queue = DispatchQueue(label: "dev.andriitk.unibrow.control")
    private let logger = Logger(subsystem: "dev.andriitk.unibrow", category: "control")
    private var listener: (source: any DispatchSourceRead, device: dev_t, inode: ino_t)?
    private var open = 0

    init(path: String, handler: @escaping Handler) {
        self.path = path
        self.handler = handler
    }

    func start() throws(StartError) {
        let directory = URL(filePath: path).deletingLastPathComponent()
        try? FileManager.default.createDirectory(
            at: directory, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        if let probe = try? UnixSocket.connect(path: path) {
            Darwin.close(probe)
            throw .alreadyOwned
        }
        let fd: Int32
        do throws(UnixSocket.Error) {
            fd = try UnixSocket.listen(path: path, backlog: 8)
        } catch {
            throw .socket(error.description)
        }
        var info = stat()
        guard lstat(path, &info) == 0 else {
            Darwin.close(fd)
            throw .socket("lstat failed")
        }
        UnixSocket.setNonBlocking(fd)
        let source = DispatchSource.makeReadSource(fileDescriptor: fd, queue: queue)
        source.setEventHandler { [weak self] in self?.acceptPending(fd) }
        source.setCancelHandler { Darwin.close(fd) }
        queue.sync { listener = (source, info.st_dev, info.st_ino) }
        source.resume()
        logger.info("Listening for the unibrow command on \(self.path, privacy: .public)")
    }

    /// Idempotent. Answers already being written are finished by their own tasks.
    func stop() {
        queue.sync {
            guard let listener else { return }
            self.listener = nil
            var info = stat()
            if lstat(path, &info) == 0, info.st_dev == listener.device, info.st_ino == listener.inode {
                unlink(path)
            }
            listener.source.cancel()
        }
    }

    // MARK: - Queue-confined

    private func acceptPending(_ listenFD: Int32) {
        while true {
            let fd = accept(listenFD, nil, nil)
            guard fd >= 0 else { return } // EAGAIN: drained
            guard UnixSocket.peerUID(of: fd) == getuid(), open < Self.maxConnections else {
                Darwin.close(fd)
                continue
            }
            _ = fcntl(fd, F_SETFD, FD_CLOEXEC)
            var on: Int32 = 1
            setsockopt(fd, SOL_SOCKET, SO_NOSIGPIPE, &on, socklen_t(MemoryLayout<Int32>.size))
            // The accepted socket inherits the listener's non-blocking mode; the reads and the write below block,
            // bounded by the request timeout and a send timeout.
            _ = fcntl(fd, F_SETFL, fcntl(fd, F_GETFL) & ~O_NONBLOCK)
            var timeout = timeval(tv_sec: 2, tv_usec: 0)
            setsockopt(fd, SOL_SOCKET, SO_SNDTIMEO, &timeout, socklen_t(MemoryLayout<timeval>.size))
            open += 1
            let handler = handler
            Task.detached { [weak self] in
                await Self.serve(fd, handler: handler)
                Darwin.close(fd)
                guard let self else { return }
                queue.async { self.open -= 1 }
            }
        }
    }

    private static func serve(_ fd: Int32, handler: Handler) async {
        let deadline = ContinuousClock.now + requestTimeout
        guard
            let line = try? UnixSocket.readLine(
                from: fd, maxBytes: AppControl.maxMessageBytes, checkIntervalMilliseconds: 200,
                shouldGiveUp: { ContinuousClock.now >= deadline })
        else { return }
        let reply: Reply
        if let request = try? AppControl.unframe(AppControl.Request.self, from: line) {
            if request.version == AppControl.version {
                reply = await handler(request)
            } else {
                reply = Reply(
                    AppControl.Response(
                        status: nil,
                        problems: [
                            "This unibrow command speaks control protocol \(request.version), the running Unibrow "
                                + "\(AppControl.version). Quit Unibrow and start it again."
                        ]))
            }
        } else {
            reply = Reply(AppControl.Response(status: nil, problems: ["The running Unibrow could not read the request."]))
        }
        if let frame = try? AppControl.frame(reply.response) { try? UnixSocket.writeAll(frame, to: fd) }
        if let afterReply = reply.afterReply { await MainActor.run { afterReply() } }
    }
}
