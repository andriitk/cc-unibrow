import AppKit
import Foundation
import os
import Security
import UnibrowCore

/// Installs a newer release over the running app: download, check, replace,
/// relaunch. Nothing is trusted because of where it came from: the download
/// must match its checksum, be Unibrow in exactly the announced version, be
/// signed with a Developer ID certificate of the team that signed the running
/// app, and pass Gatekeeper (notarized). Any miss leaves the app as it is.
enum AppUpdater {
    enum Failure: Error, Equatable {
        /// This copy is not signed with a Developer ID (a build from source):
        /// there is no team to compare an update with.
        case notUpdatable
        case download
        case checksum
        case unpack
        case wrongApp
        case signature
        case notNotarized
        case replace(String)

        var text: String {
            switch self {
            case .notUpdatable: "This copy of Unibrow was built from source and cannot update itself."
            case .download: "The update could not be downloaded. Check your connection and try again."
            case .checksum: "The download did not match its checksum, so it was not installed."
            case .unpack: "The download could not be unpacked."
            case .wrongApp: "The download is not the announced version of Unibrow, so it was not installed."
            case .signature: "The download is not signed by Unibrow's developer, so it was not installed."
            case .notNotarized: "macOS did not accept the download, so it was not installed."
            case .replace(let reason): "The new version could not be put in place: \(reason)"
            }
        }
    }

    private static let logger = Logger(subsystem: "dev.andriitk.unibrow", category: "update")
    static let bundleID = "dev.andriitk.unibrow"
    /// A universal app is a few megabytes; far more than that is not ours.
    static let maxDownloadBytes = 200 * 1024 * 1024

    /// The team that signed the running app with a Developer ID; `nil` for an
    /// ad-hoc build.
    static func ownTeam() -> String? {
        var code: SecCode?
        guard SecCodeCopySelf([], &code) == errSecSuccess, let code else { return nil }
        var staticCode: SecStaticCode?
        guard SecCodeCopyStaticCode(code, [], &staticCode) == errSecSuccess, let staticCode else { return nil }
        var info: CFDictionary?
        guard SecCodeCopySigningInformation(staticCode, SecCSFlags(rawValue: kSecCSSigningInformation), &info)
            == errSecSuccess,
            let team = (info as? [String: Any])?[kSecCodeInfoTeamIdentifier as String] as? String,
            let requirement = UpdateCheck.developerIDRequirement(team: team),
            meets(requirement, at: Bundle.main.bundleURL)
        else { return nil }
        return team
    }

    /// Downloads, checks and installs `version` over `target` (the running
    /// app's bundle). Returns `nil` when the new version is in place.
    /// `progress` hears which step starts (downloading, then checking); it may be called on any thread.
    static func install(
        version: String, over target: URL, progress: @Sendable (UpdateFlow.Phase) -> Void = { _ in }
    ) async -> Failure? {
        guard let team = ownTeam(), let requirement = UpdateCheck.developerIDRequirement(team: team),
              let downloads = UpdateCheck.downloads(version: version)
        else { return .notUpdatable }
        // Never sideways or back: only a version above the running one.
        guard let current = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String,
              UpdateCheck.isNewer(version, than: current)
        else { return .wrongApp }

        let work = FileManager.default.temporaryDirectory.appending(path: "unibrow-update-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: work) }
        do {
            try FileManager.default.createDirectory(
                at: work, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        } catch {
            return .replace(error.localizedDescription)
        }

        progress(.downloading)
        guard let archive = await fetch(downloads.app, limit: maxDownloadBytes),
              let checksumFile = await fetch(downloads.checksum, limit: 4096)
        else { return .download }
        progress(.checking)
        guard let expected = UpdateCheck.checksum(inFile: String(decoding: checksumFile, as: UTF8.self)),
              UpdateCheck.sha256(of: archive) == expected
        else { return .checksum }

        let zip = work.appending(path: "Unibrow.zip")
        let unpacked = work.appending(path: "unpacked.noindex")
        do { try archive.write(to: zip) } catch { return .unpack }
        guard run("/usr/bin/ditto", ["-x", "-k", zip.path(percentEncoded: false), unpacked.path(percentEncoded: false)])
        else { return .unpack }

        let app = unpacked.appending(path: "Unibrow.app")
        guard let bundle = Bundle(url: app), bundle.bundleIdentifier == bundleID,
              bundle.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String == version
        else { return .wrongApp }
        guard meets(requirement, at: app) else { return .signature }
        guard run("/usr/sbin/spctl", ["--assess", "--type", "execute", app.path(percentEncoded: false)]) else {
            return .notNotarized
        }

        do {
            _ = try FileManager.default.replaceItemAt(target, withItemAt: app)
        } catch {
            logger.error("Cannot replace the app: \(error.localizedDescription, privacy: .public)")
            return .replace(error.localizedDescription)
        }
        logger.info("Updated to \(version, privacy: .public)")
        return nil
    }

    /// Starts the app at `target` a second from now: call it right before quitting, with everything already
    /// stopped, so that the quit is immediate and the app that opens is the new one.
    @MainActor
    static func openAfterQuit(_ target: URL) {
        let process = Process()
        process.executableURL = URL(filePath: "/bin/sh")
        process.arguments = ["-c", "sleep 1; /usr/bin/open \"$0\"", target.path(percentEncoded: false)]
        try? process.run()
    }

    /// `Unibrow update`: the same update from a script, without the app's
    /// windows. Prints what happened; the app is not started.
    static func runFromCommandLine() async -> Int32 {
        func say(_ line: String) { FileHandle.standardError.write(Data((line + "\n").utf8)) }
        guard let current = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String else {
            say(Failure.notUpdatable.text)
            return 1
        }
        guard let data = await fetch(UpdateCheck.latestReleaseURL, limit: 1_000_000, accept: "application/vnd.github+json"),
              let release = UpdateCheck.release(fromLatestJSON: data)
        else {
            say("Could not check for updates.")
            return 1
        }
        guard case .newer = UpdateCheck.outcome(current: current, latest: release) else {
            say("Unibrow \(current) is up to date.")
            return 0
        }
        if let failure = await install(version: release.version, over: Bundle.main.bundleURL) {
            say(failure.text)
            return 1
        }
        say("Updated Unibrow \(current) to \(release.version).")
        return 0
    }

    // MARK: - Parts

    static func fetch(_ url: URL, limit: Int, accept: String? = nil) async -> Data? {
        var request = URLRequest(url: url, timeoutInterval: 60)
        request.cachePolicy = .reloadIgnoringLocalCacheData
        if let accept { request.setValue(accept, forHTTPHeaderField: "Accept") }
        guard let (data, response) = try? await URLSession(configuration: .ephemeral).data(for: request),
              (response as? HTTPURLResponse)?.statusCode == 200, data.count <= limit
        else { return nil }
        return data
    }

    private static func meets(_ requirement: String, at url: URL) -> Bool {
        var code: SecStaticCode?
        var needed: SecRequirement?
        guard SecStaticCodeCreateWithPath(url as CFURL, [], &code) == errSecSuccess, let code,
              SecRequirementCreateWithString(requirement as CFString, [], &needed) == errSecSuccess, let needed
        else { return false }
        let flags = SecCSFlags(rawValue: kSecCSCheckAllArchitectures | kSecCSCheckNestedCode | kSecCSStrictValidate)
        return SecStaticCodeCheckValidity(code, flags, needed) == errSecSuccess
    }

    private static func run(_ tool: String, _ arguments: [String]) -> Bool {
        let process = Process()
        process.executableURL = URL(filePath: tool)
        process.arguments = arguments
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        do { try process.run() } catch { return false }
        process.waitUntilExit()
        return process.terminationStatus == 0
    }
}
