import Testing
@testable import UnibrowApp

/// What the command line asks for before anything starts.
@Suite struct LaunchArgumentsTests {
    private func request(_ arguments: String...) -> LaunchArguments.Request {
        LaunchArguments.request(["/Applications/Unibrow.app/Contents/MacOS/Unibrow"] + arguments)
    }

    @Test func noArgumentStartsTheApp() {
        #expect(request() == .proceed)
        #expect(LaunchArguments.request([]) == .proceed)
    }

    @Test(arguments: ["connect", "disconnect", "status", "update", "screen"])
    func aVerbRuns(verb: String) {
        #expect(request(verb) == .proceed)
    }

    @Test(arguments: ["help", "--help", "-h"])
    func helpPrintsTheUsageAndIsNotAMistake(word: String) {
        #expect(request(word) == .usage(code: 0))
    }

    @Test(arguments: ["version", "--version"])
    func versionIsPrinted(word: String) {
        #expect(request(word) == .version)
    }

    /// These used to start a second copy of the app.
    @Test func anUnknownWordOrAVerbWithMoreWordsIsAMistake() {
        #expect(request("staus") == .usage(code: LaunchArguments.usageError))
        #expect(request("status", "now") == .usage(code: LaunchArguments.usageError))
    }

    /// macOS and a debugger add their own; they must not stop the app from starting.
    @Test func argumentsTheSystemAddsStartTheApp() {
        #expect(request("-NSDocumentRevisionsDebugMode", "YES") == .proceed)
        #expect(request("-AppleLanguages", "(en)") == .proceed)
        #expect(request("-psn_0_12345") == .proceed)
    }

    @Test func theUsageNamesEveryVerb() {
        for verb in LaunchArguments.verbs { #expect(LaunchArguments.usage.contains(verb)) }
    }
}
