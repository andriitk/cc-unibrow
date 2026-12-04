public import Foundation

/// How the command's output is drawn. Colour and animation only in a terminal (docs/CLI.md, rule 4); the words are
/// the same either way.
public struct ConsoleStyle: Sendable, Equatable {
    /// ANSI colours.
    public var colour: Bool
    /// A spinner on the running step, replaced in place by its result.
    public var animation: Bool

    public init(colour: Bool, animation: Bool) {
        self.colour = colour
        self.animation = animation
    }

    /// Line-by-line text: a pipe, a file, `NO_COLOR`, `TERM=dumb`.
    public static let plain = ConsoleStyle(colour: false, animation: false)
    public static let rich = ConsoleStyle(colour: true, animation: true)

    /// `isTerminal`: standard output is a terminal. `NO_COLOR` (any value, https://no-color.org) and `TERM=dumb`
    /// turn both off: a terminal that cannot colour cannot redraw a line either.
    public static func detect(isTerminal: Bool, environment: [String: String]) -> ConsoleStyle {
        guard isTerminal, environment["NO_COLOR"].map({ !$0.isEmpty }) != true, environment["TERM"] != "dumb"
        else { return .plain }
        return .rich
    }
}

/// The marks of docs/CLI.md, rule 3. Each is followed by words; none is the only carrier of meaning.
public enum ConsoleMark: String, Sendable, Equatable {
    case done = "✓"
    case failed = "✗"
    case skipped = "–"
    case waiting = "…"
    case fact = "•"
    case hint = "→"

    var colour: String {
        switch self {
        case .done: "32"
        case .failed: "31"
        case .waiting: "33"
        case .hint: "36"
        case .skipped, .fact: "2"
        }
    }
}

/// Where the command reads and writes. The product uses ``standard``; tests collect the text.
public struct ConsoleStreams: Sendable {
    /// Standard output, as is (no newline added).
    public var out: @Sendable (String) -> Void
    /// Standard error, as is.
    public var err: @Sendable (String) -> Void
    /// One line from standard input; `nil` at its end.
    public var readLine: @Sendable () -> String?
    /// Standard input is a terminal: a question can be asked.
    public var inputIsTerminal: Bool

    public init(
        out: @escaping @Sendable (String) -> Void, err: @escaping @Sendable (String) -> Void,
        readLine: @escaping @Sendable () -> String?, inputIsTerminal: Bool
    ) {
        self.out = out
        self.err = err
        self.readLine = readLine
        self.inputIsTerminal = inputIsTerminal
    }

    public static var standard: ConsoleStreams {
        ConsoleStreams(
            out: { FileHandle.standardOutput.write(Data($0.utf8)) },
            err: { FileHandle.standardError.write(Data($0.utf8)) },
            readLine: { Swift.readLine(strippingNewline: true) },
            inputIsTerminal: isatty(STDIN_FILENO) == 1)
    }
}

/// One line of a ``Console/section(_:rows:)``: a key, its value and the mark in front.
public struct ConsoleRow: Sendable, Equatable {
    public var mark: ConsoleMark
    public var key: String
    public var value: String

    public init(_ key: String, _ value: String, mark: ConsoleMark = .fact) {
        self.mark = mark
        self.key = key
        self.value = value
    }
}

/// A titled group of rows in `unibrow status`.
public struct ConsoleSection: Sendable, Equatable {
    public var title: String
    public var rows: [ConsoleRow]

    public init(_ title: String, rows: [ConsoleRow]) {
        self.title = title
        self.rows = rows
    }
}

/// The one output layer of the `unibrow` command (docs/CLI.md): steps with their state as they happen, a final
/// line, aligned key and value lines, questions. Every command prints through it, so they all read the same.
///
/// Safe to call from any thread: the spinner's timer and a Ctrl-C handler write while a command waits. All mutable
/// state is behind `lock` (hence `@unchecked Sendable`).
public final class Console: @unchecked Sendable {
    public let style: ConsoleStyle
    /// `--quiet`: only the final line and problems.
    public let isQuiet: Bool
    /// Standard input is a terminal.
    public var canAsk: Bool { streams.inputIsTerminal }

    private let streams: ConsoleStreams
    private let lock = NSLock()
    private var running: (text: String, detail: String?)?
    private var frame = 0
    private var timer: (any DispatchSourceTimer)?
    private let timerQueue = DispatchQueue(label: "dev.andriitk.unibrow.console")

    private static let frames = ["⠋", "⠙", "⠹", "⠸", "⠼", "⠴", "⠦", "⠧", "⠇", "⠏"]

    public init(streams: ConsoleStreams = .standard, style: ConsoleStyle, isQuiet: Bool = false) {
        self.streams = streams
        self.style = style
        self.isQuiet = isQuiet
    }

    // MARK: - Lines

    /// A line of plain information (not in `--quiet`).
    public func say(_ text: String = "") {
        guard !isQuiet else { return }
        write(text + "\n")
    }

    /// A line with a mark in front (not in `--quiet`): something done at once, skipped, or a fact.
    public func mark(_ mark: ConsoleMark, _ text: String) {
        guard !isQuiet else { return }
        write(marked(mark, text) + "\n")
    }

    /// What to run next (`→`). Shown in `--quiet` too: it is what a script's log should keep.
    public func hint(_ text: String) {
        write(marked(.hint, text) + "\n", closing: true)
    }

    /// The final line of a command that worked: what is true now. Always printed; ends a running step.
    public func finish(_ text: String, mark: ConsoleMark = .done) {
        write(marked(mark, text) + "\n", closing: true)
    }

    /// A problem, to standard error. Always printed; ends a running step.
    public func problem(_ text: String) {
        write(marked(.failed, text) + "\n", toError: true, closing: true)
    }

    /// More about a problem (how to fix it), to standard error, without a mark.
    public func advice(_ text: String) {
        write("  " + text + "\n", toError: true)
    }

    /// Text as it is, to standard output (the usage text, a log line).
    public func raw(_ text: String) {
        write(text)
    }

    /// A value to copy or compare, set apart in a frame so it reads at a glance (a pairing code).
    public func display(_ value: String) {
        let inner = "   \(value)   "
        let bar = String(repeating: "─", count: inner.count)
        write("\n  ┌\(bar)┐\n  │\(paint(inner, "1"))│\n  └\(bar)┘\n\n")
    }

    /// Titled groups of aligned key and value lines. Keys of all the sections share one column.
    public func sections(_ sections: [ConsoleSection]) {
        let width = sections.flatMap(\.rows).map(\.key.count).max() ?? 0
        var text = ""
        for section in sections {
            text += paint(section.title, "1") + "\n"
            for row in section.rows {
                let key = row.key.padding(toLength: width, withPad: " ", startingAt: 0)
                text += "  \(paint(row.mark.rawValue, row.mark.colour)) \(key)  \(row.value)\n"
            }
        }
        write(text)
    }

    // MARK: - Steps

    /// Announces a step that takes time (`text`, without the ellipsis). End it with ``end(_:_:)``. In a terminal the
    /// line shows a spinner and is replaced by the result; elsewhere it is a line of its own.
    public func begin(_ text: String) {
        guard !isQuiet else { return }
        lock.lock()
        defer { lock.unlock() }
        closeRunningLocked()
        running = (text, nil)
        if style.animation {
            drawRunningLocked()
            let timer = DispatchSource.makeTimerSource(queue: timerQueue)
            timer.schedule(deadline: .now() + .milliseconds(90), repeating: .milliseconds(90))
            timer.setEventHandler { [weak self] in self?.tick() }
            timer.resume()
            self.timer = timer
        } else {
            streams.out("  \(text)…\n")
        }
    }

    /// What the running step waits for right now (a countdown, a size). Redrawn in place in a terminal; elsewhere
    /// printed only when `announce` (a change worth a line of its own).
    public func progress(_ detail: String, announce: Bool = false) {
        guard !isQuiet else { return }
        lock.lock()
        defer { lock.unlock() }
        guard running != nil else { return }
        running?.detail = detail
        if style.animation {
            drawRunningLocked()
        } else if announce {
            streams.out("  \(detail)\n")
        }
    }

    /// Ends the running step with its result. A failure goes to standard error and is printed in `--quiet` too.
    public func end(_ mark: ConsoleMark, _ text: String) {
        lock.lock()
        defer { lock.unlock() }
        closeRunningLocked()
        if mark == .failed {
            streams.err(marked(mark, text) + "\n")
        } else if !isQuiet {
            streams.out(marked(mark, text) + "\n")
        }
    }

    /// Whether a step is running (Ctrl-C then has something to say about it).
    public var runningStep: String? {
        lock.lock()
        defer { lock.unlock() }
        return running?.text
    }

    // MARK: - Questions

    public enum Answer: Sendable, Equatable {
        case yes
        case no
        /// Standard input is not a terminal: the question was not asked.
        case cannotAsk
    }

    /// Asks `question` and takes only a typed `yes` (or `y`). With no terminal on standard input nothing is asked.
    public func ask(_ question: String) -> Answer {
        guard canAsk else { return .cannotAsk }
        write(question + " Type yes to go on: ")
        let answer = streams.readLine()?.trimmingCharacters(in: .whitespaces).lowercased()
        return answer == "yes" || answer == "y" ? .yes : .no
    }

    // MARK: - Private

    private func marked(_ mark: ConsoleMark, _ text: String) -> String {
        "\(paint(mark.rawValue, mark.colour)) \(text)"
    }

    private func paint(_ text: String, _ code: String) -> String {
        style.colour ? "\u{1B}[\(code)m\(text)\u{1B}[0m" : text
    }

    /// Writes around a running spinner: the line is cleared, the text printed, the spinner drawn again. `closing`
    /// ends the running step instead (a final line or a problem is its result).
    private func write(_ text: String, toError: Bool = false, closing: Bool = false) {
        lock.lock()
        defer { lock.unlock() }
        if closing {
            closeRunningLocked()
        } else if running != nil, style.animation {
            streams.out("\r\u{1B}[2K")
        }
        (toError ? streams.err : streams.out)(text)
        if running != nil, style.animation { drawRunningLocked() }
    }

    private func tick() {
        lock.lock()
        defer { lock.unlock() }
        guard running != nil else { return }
        frame = (frame + 1) % Self.frames.count
        drawRunningLocked()
    }

    private func drawRunningLocked() {
        guard let running else { return }
        let detail = running.detail.map { "  " + paint($0, "2") } ?? ""
        streams.out("\r\u{1B}[2K\(paint(Self.frames[frame], "36")) \(running.text)…\(detail)")
    }

    private func closeRunningLocked() {
        guard running != nil else { return }
        timer?.cancel()
        timer = nil
        running = nil
        if style.animation { streams.out("\r\u{1B}[2K") }
    }
}
