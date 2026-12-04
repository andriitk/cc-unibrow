import Foundation
import Testing
import UnibrowCore

/// The output layer every `unibrow` command prints through (docs/CLI.md).
@Suite("Console")
struct ConsoleTests {
    final class Capture: @unchecked Sendable {
        private let lock = NSLock()
        private var outText = ""
        private var errText = ""
        var out: String { lock.withLock { outText } }
        var err: String { lock.withLock { errText } }

        func streams(answers: [String] = [], terminal: Bool = false) -> ConsoleStreams {
            nonisolated(unsafe) var answers = answers
            let lock = NSLock()
            return ConsoleStreams(
                out: { [self] text in self.lock.withLock { outText += text } },
                err: { [self] text in self.lock.withLock { errText += text } },
                readLine: { lock.withLock { answers.isEmpty ? nil : answers.removeFirst() } },
                inputIsTerminal: terminal)
        }
    }

    @Test func colourAndAnimationOnlyInATerminalThatCanDrawThem() {
        #expect(ConsoleStyle.detect(isTerminal: true, environment: ["TERM": "xterm-256color"]) == .rich)
        #expect(ConsoleStyle.detect(isTerminal: false, environment: [:]) == .plain)
        #expect(ConsoleStyle.detect(isTerminal: true, environment: ["NO_COLOR": "1"]) == .plain)
        #expect(ConsoleStyle.detect(isTerminal: true, environment: ["NO_COLOR": ""]) == .rich)
        #expect(ConsoleStyle.detect(isTerminal: true, environment: ["TERM": "dumb"]) == .plain)
    }

    @Test func plainStepsAreLinesResultsGoToOutputProblemsToError() {
        let capture = Capture()
        let console = Console(streams: capture.streams(), style: .plain)
        console.begin("Checking for updates")
        console.progress("12 MB of 20 MB")
        console.progress("verifying", announce: true)
        console.end(.done, "Checked")
        console.mark(.skipped, "Nothing to do")
        console.problem("It broke")
        console.advice("Try again")
        console.finish("All done")
        #expect(
            capture.out == """
                  Checking for updates…
                  verifying
                ✓ Checked
                – Nothing to do
                ✓ All done

                """)
        #expect(capture.err == "✗ It broke\n  Try again\n")
        // Not a single escape sequence when not in a terminal.
        #expect(!capture.out.contains("\u{1B}") && !capture.err.contains("\u{1B}"))
    }

    @Test func aFailedStepGoesToErrorEvenWhenQuiet() {
        let capture = Capture()
        let console = Console(streams: capture.streams(), style: .plain, isQuiet: true)
        console.begin("Downloading")
        console.say("detail")
        console.mark(.done, "step")
        console.end(.failed, "Download failed")
        console.hint("Run it again")
        console.finish("Final")
        #expect(capture.out == "→ Run it again\n✓ Final\n")
        #expect(capture.err == "✗ Download failed\n")
    }

    @Test func aTerminalGetsColourAndTheSpinnerLineIsClearedByTheResult() {
        let capture = Capture()
        let console = Console(streams: capture.streams(), style: .rich)
        console.begin("Starting Unibrow")
        console.end(.done, "Started")
        #expect(capture.out.contains("Starting Unibrow…"))
        #expect(capture.out.hasSuffix("\r\u{1B}[2K\u{1B}[32m✓\u{1B}[0m Started\n"))
        #expect(console.runningStep == nil)
    }

    @Test func sectionsAlignTheirKeysInOneColumn() {
        let capture = Capture()
        let console = Console(streams: capture.streams(), style: .plain)
        console.sections([
            ConsoleSection("A", rows: [ConsoleRow("Key", "1", mark: .done)]),
            ConsoleSection("B", rows: [ConsoleRow("Longer key", "2")]),
        ])
        #expect(capture.out == "A\n  ✓ Key         1\nB\n  • Longer key  2\n")
    }

    @Test func onlyATypedYesConfirmsAndWithoutATerminalNothingIsAsked() {
        let yes = Capture()
        #expect(Console(streams: yes.streams(answers: [" YES "], terminal: true), style: .plain).ask("Go?") == .yes)
        #expect(yes.out == "Go? Type yes to go on: ")
        let other = Capture()
        #expect(Console(streams: other.streams(answers: ["sure"], terminal: true), style: .plain).ask("Go?") == .no)
        let closed = Capture()
        #expect(Console(streams: closed.streams(terminal: true), style: .plain).ask("Go?") == .no)
        let piped = Capture()
        #expect(Console(streams: piped.streams(answers: ["yes"]), style: .plain).ask("Go?") == .cannotAsk)
        #expect(piped.out.isEmpty)
    }

    @Test func ctrlCRunsTheRegisteredUndoOnce() {
        let interrupts = CommandInterrupts()
        #expect(interrupts.fire() == nil)
        interrupts.onInterrupt { "Pairing cancelled." }
        #expect(interrupts.fire() == "Pairing cancelled.")
        #expect(interrupts.fire() == nil)
    }
}
