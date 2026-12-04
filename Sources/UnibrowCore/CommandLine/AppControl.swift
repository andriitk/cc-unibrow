public import Foundation

/// How the `unibrow` command reaches the running app: a Unix socket in the app's own folder, one JSON line each
/// way, then the connection closes. For what only the app can do (quit properly, the login item, a complete
/// uninstall) and for what only it knows (that it runs, what its menu shows). Never a network listener; both ends
/// check that the peer is the same user.
public enum AppControl {
    /// Wire version. A request of another version is answered with an error that names both.
    public static let version = 1
    public static let socketName = "control.sock"
    /// Overrides the socket path for the app and the command (tests, a development copy next to the installed app).
    public static let environmentKey = "UNIBROW_CONTROL_SOCKET"
    /// Upper bound for one line.
    public static let maxMessageBytes = 64 << 10

    /// The override, else `control.sock` in `supportDirectory`. No default for the folder: the caller names it.
    public static func socketPath(environment: [String: String], supportDirectory: URL) -> String {
        if let override = environment[environmentKey], !override.isEmpty { return override }
        return supportDirectory.appending(path: socketName).path(percentEncoded: false)
    }

    public enum Command: String, Codable, Sendable {
        case status
        /// The menu's Quit: everything is stopped first, then the app goes.
        case quit
        /// Reads (`enabled == nil`) or sets the login item.
        case autostart
        /// The menu's Uninstall without its questions; `flags` go to the extension.
        case uninstall
        /// Claude Code's settings changed under the app: read them again.
        case refresh
    }

    public struct Request: Codable, Sendable, Equatable {
        public var version: Int
        public var command: Command
        public var enabled: Bool?
        public var flags: [String]?

        public init(_ command: Command, enabled: Bool? = nil, flags: [String]? = nil, version: Int = AppControl.version) {
            self.version = version
            self.command = command
            self.enabled = enabled
            self.flags = flags
        }
    }

    /// What the app says about itself.
    public struct Status: Codable, Sendable, Equatable {
        public var appVersion: String?
        /// The app's process, so `quit` can wait until it is gone.
        public var processID: Int32?
        /// The path of the running app's bundle.
        public var bundlePath: String?
        public var startsAtLogin: Bool
        /// The app's own hooks are in Claude Code's settings.
        public var hooksConnected: Bool
        /// A newer release the app knows of.
        public var availableUpdate: String?
        public var lastUpdateCheck: Date?
        /// `false`: this build leaves installing updates to whoever built it.
        public var installsUpdates: Bool
        /// The screens the app sees, by name; empty with no display.
        public var screens: [String]

        public init(
            appVersion: String? = nil, processID: Int32? = nil, bundlePath: String? = nil, startsAtLogin: Bool = false,
            hooksConnected: Bool = false, availableUpdate: String? = nil, lastUpdateCheck: Date? = nil,
            installsUpdates: Bool = true, screens: [String] = []
        ) {
            self.appVersion = appVersion
            self.processID = processID
            self.bundlePath = bundlePath
            self.startsAtLogin = startsAtLogin
            self.hooksConnected = hooksConnected
            self.availableUpdate = availableUpdate
            self.lastUpdateCheck = lastUpdateCheck
            self.installsUpdates = installsUpdates
            self.screens = screens
        }
    }

    public struct Response: Codable, Sendable, Equatable {
        public var version: Int
        /// The status after the action.
        public var status: Status?
        /// Why the action was not done, one sentence each; `nil` or empty when it was.
        public var problems: [String]?

        public init(status: Status?, problems: [String]? = nil, version: Int = AppControl.version) {
            self.version = version
            self.status = status
            self.problems = problems
        }
    }

    public static func frame(_ value: some Encodable) throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        encoder.dateEncodingStrategy = .secondsSince1970
        var data = try encoder.encode(value)
        data.append(WireProtocol.delimiter)
        return data
    }

    public static func unframe<T: Decodable>(_ type: T.Type, from line: Data) throws -> T {
        guard line.count <= maxMessageBytes else {
            throw DecodingError.dataCorrupted(.init(codingPath: [], debugDescription: "too large"))
        }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .secondsSince1970
        return try decoder.decode(type, from: line)
    }
}

/// Why a request did not get its answer.
public enum AppControlError: Error, Equatable, Sendable {
    /// Nothing listens: the app is not running (or is a version without the socket).
    case notRunning
    /// The socket belongs to another user: nothing was sent.
    case foreignOwner
    case timedOut
    /// The app speaks another version of the protocol.
    case versionMismatch(app: Int)
    case malformedResponse
    /// The app did not do it; its sentences.
    case refused([String])
    case socket(String)

    /// In words, for the terminal.
    public var text: String {
        switch self {
        case .notRunning: "Unibrow is not running."
        case .foreignOwner: "Unibrow's control socket belongs to another user, so it was not used."
        case .timedOut: "Unibrow did not answer in time."
        case .versionMismatch(let app):
            "The running Unibrow speaks control protocol \(app), this command \(AppControl.version). "
                + "Quit Unibrow and start it again."
        case .malformedResponse: "Unibrow sent an answer this command cannot read."
        case .refused(let problems): problems.joined(separator: " ")
        case .socket(let reason): "Unibrow could not be reached: \(reason)"
        }
    }
}

/// Sends one request to the running app. A protocol, so a command's flow is tested without a socket.
public protocol AppControlSending: Sendable {
    func send(_ request: AppControl.Request, timeout: Duration) throws(AppControlError) -> AppControl.Status
}

extension AppControlSending {
    public func send(_ request: AppControl.Request) throws(AppControlError) -> AppControl.Status {
        try send(request, timeout: .seconds(10))
    }

    /// The app's status, or `nil` when it is not running. Other failures are thrown: they are not "not running".
    public func statusIfRunning() throws(AppControlError) -> AppControl.Status? {
        do throws(AppControlError) {
            return try send(AppControl.Request(.status))
        } catch {
            if error == .notRunning { return nil }
            throw error
        }
    }
}

/// The command's end of the socket: one blocking request per connection (a short-lived terminal process).
public struct AppControlClient: AppControlSending {
    public let path: String

    public init(path: String) {
        self.path = path
    }

    public func send(_ request: AppControl.Request, timeout: Duration) throws(AppControlError) -> AppControl.Status {
        let fd: Int32
        do throws(UnixSocket.Error) {
            fd = try UnixSocket.connect(path: path)
        } catch {
            switch error.code {
            case ENOENT, ECONNREFUSED, ENOTDIR: throw .notRunning
            default: throw .socket(error.description)
            }
        }
        defer { close(fd) }
        // Never talk to a socket someone else planted.
        guard UnixSocket.peerUID(of: fd) == getuid() else { throw .foreignOwner }
        guard let frame = try? AppControl.frame(request) else { throw .malformedResponse }
        do throws(UnixSocket.Error) {
            try UnixSocket.writeAll(frame, to: fd)
        } catch {
            throw .socket(error.description)
        }
        let deadline = ContinuousClock.now + timeout
        let line: Data?
        do throws(UnixSocket.Error) {
            line = try UnixSocket.readLine(
                from: fd, maxBytes: AppControl.maxMessageBytes, checkIntervalMilliseconds: 200,
                shouldGiveUp: { ContinuousClock.now >= deadline })
        } catch {
            throw .socket(error.description)
        }
        guard let line else {
            throw ContinuousClock.now >= deadline ? .timedOut : .malformedResponse
        }
        guard let response = try? AppControl.unframe(AppControl.Response.self, from: line) else {
            throw .malformedResponse
        }
        if let problems = response.problems, !problems.isEmpty { throw .refused(problems) }
        guard response.version == AppControl.version else { throw .versionMismatch(app: response.version) }
        guard let status = response.status else { throw .malformedResponse }
        return status
    }
}
