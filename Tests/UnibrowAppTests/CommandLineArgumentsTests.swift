import Foundation
import Testing
@testable import UnibrowApp
import UnibrowCore

/// What `unibrow …` asks for, decided before anything starts.
@Suite("unibrow: arguments and usage")
struct CommandLineArgumentsTests {
    private func request(_ words: String..., added: CommandLineExtension = .none) -> CommandLineArguments.Request {
        CommandLineArguments.request(["/Applications/Unibrow.app/Contents/MacOS/Unibrow"] + words, extension: added)
    }

    private static let link = CommandLineExtension(
        title: "Extra",
        commands: [
            ExtraCommand(name: "pair", help: "Pair something") { _ in 0 },
            ExtraCommand(name: "secret", help: "Developer only", isListed: false) { _ in 0 },
        ],
        uninstall: .init(removes: ["more"], flags: [("--leave-it", "Leave it")], needsRunningApp: { false }))

    @Test func noWordOrOneTheSystemAddedStartsTheApp() {
        #expect(request() == .startApp)
        #expect(request("-NSDocumentRevisionsDebugMode", "YES") == .startApp)
        #expect(request("-psn_0_12345") == .startApp)
    }

    @Test func eachOwnCommandIsRecognisedWithItsWords() {
        #expect(request("status") == .run(.status, quiet: false))
        #expect(request("connect") == .run(.connect, quiet: false))
        #expect(request("disconnect") == .run(.disconnect, quiet: false))
        #expect(request("start") == .run(.start, quiet: false))
        #expect(request("quit", "--quiet") == .run(.quit, quiet: true))
        #expect(request("update", "-q") == .run(.update, quiet: true))
        #expect(request("autostart") == .run(.autostart(nil), quiet: false))
        #expect(request("autostart", "on") == .run(.autostart(true), quiet: false))
        #expect(request("autostart", "off") == .run(.autostart(false), quiet: false))
        #expect(request("uninstall") == .run(.uninstall(yes: false, flags: []), quiet: false))
        #expect(request("uninstall", "--yes") == .run(.uninstall(yes: true, flags: []), quiet: false))
        #expect(request("logs") == .run(.logs(last: nil), quiet: false))
        #expect(request("logs", "--last", "10m") == .run(.logs(last: "10m"), quiet: false))
        #expect(request("screen") == .run(.screen, quiet: false))
        #expect(request("help") == .help)
        #expect(request("--help") == .help)
        #expect(request("version") == .version)
        #expect(request("--version") == .version)
    }

    @Test func mistakesAreUsageErrorsThatSayWhat() {
        #expect(request("frobnicate") == .mistake("Unknown command: frobnicate"))
        #expect(request("status", "now") == .mistake("status does not take now."))
        #expect(request("autostart", "maybe") == .mistake("autostart takes on or off, or nothing to say whether it is on."))
        #expect(request("uninstall", "--force") == .mistake("uninstall does not take --force."))
        // `--last` reaches the `log` tool, so only a plain time span passes.
        #expect(request("logs", "--last", "10m; rm -rf ~") != .run(.logs(last: "10m; rm -rf ~"), quiet: false))
        #expect(request("logs", "--last") != .run(.logs(last: nil), quiet: false))
        // An option typed first would otherwise start a second copy of the app.
        #expect(request("--yes") == .mistake("Put the command first: unibrow <command> --yes"))
        // The old command's names are not commands.
        #expect(request("disconnect-iphone") == .mistake("Unknown command: disconnect-iphone"))
    }

    @Test func whatIsTypedIsPrintedBackInert() {
        #expect(CommandLineArguments.printable("a\u{1B}[2Jb\u{202E}c") == "a[2Jbc")
        #expect(CommandLineArguments.printable(String(repeating: "x", count: 100)).count == 40)
    }

    @Test func anExtensionAddsCommandsAndUninstallFlags() {
        let link = Self.link
        #expect(request("pair", "--quiet", added: link) == .extra(name: "pair", arguments: [], quiet: true))
        #expect(request("secret", "a", added: link) == .extra(name: "secret", arguments: ["a"], quiet: false))
        #expect(request("pair") == .mistake("Unknown command: pair"))
        #expect(
            request("uninstall", "--leave-it", "-y", added: link)
                == .run(.uninstall(yes: true, flags: ["--leave-it"]), quiet: false))
        #expect(request("uninstall", "--leave-it") == .mistake("uninstall does not take --leave-it."))
    }

    @Test func theUsageListsEveryCommandOnceInGroupsWithTheHeadlessPath() {
        let text = CommandLineArguments.usage()
        #expect(text.hasPrefix("Usage: unibrow <command>"))
        for name in ["status", "start", "quit", "autostart", "update", "uninstall", "logs", "version", "connect", "disconnect"] {
            #expect(text.contains("\n  \(name)"), "missing \(name)")
        }
        // Kept but not advertised.
        #expect(!text.contains("screen"))
        #expect(text.contains("Claude Code\n"))
        #expect(text.contains("unibrow start") && text.contains("unibrow connect") && text.contains("brew install"))
        #expect(text.contains("130 Ctrl-C"))
        #expect(!text.contains("unibrow-pro") && !text.contains("this Mac"))
    }

    @Test func theUsageShowsTheExtensionsListedCommandsAndFlags() {
        let text = CommandLineArguments.usage(extension: Self.link)
        #expect(text.contains("\nExtra\n  pair"))
        #expect(!text.contains("secret"))
        #expect(text.contains("--leave-it"))
    }

    @Test func logsFollowsOrShowsTheAppsSubsystemAndTheExtensions() {
        let added = CommandLineExtension(logPredicates: [#"subsystem BEGINSWITH "Other""#])
        #expect(
            Commands.logArguments(last: nil, added: .none)
                == ["stream", "--level", "info", "--style", "compact", "--predicate", #"subsystem == "dev.andriitk.unibrow""#])
        #expect(
            Commands.logArguments(last: "2h", added: added)
                == [
                    "show", "--last", "2h", "--info", "--style", "compact", "--predicate",
                    #"subsystem == "dev.andriitk.unibrow" OR subsystem BEGINSWITH "Other""#,
                ])
    }
}
