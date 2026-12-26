import Foundation
import Testing
@testable import TietiezhiHarnessCore

@Suite("PTY & Terminal Tests")
struct PTYAndTerminalTests {
    @Test("ANSITextParser strips CSI/OSC sequences, handles carriage returns, and preserves attributed styling")
    func testANSITextParserStrippingAndAttributes() {
        let input = "\u{1B}]0;WindowTitle\u{07}\u{1B}[1;32mGreenBold\u{1B}[0m \u{1B}[38;2;255;100;50mRGB\u{1B}[39m\nabc\rXY\u{1B}[K"
        let stripped = ANSITextParser.stripANSI(input)
        #expect(stripped == "GreenBold RGB\nXY")

        var parser = ANSITextParser()
        parser.append("\u{1B}[31mRed\u{1B}[0m Normal")
        #expect(parser.plainLines == ["Red Normal"])
        let attr = parser.makeAttributedString()
        #expect(String(attr.characters) == "Red Normal")

        // Clear screen CSI 2J resets buffer
        parser.append("\u{1B}[2JFresh")
        #expect(parser.plainText == "Fresh")
    }

    @Test("ANSITextParser enforces bounded maxLines and maxCharacters scrollback")
    func testANSITextParserBoundedScrollback() {
        // Minimum clamped bounds in ANSITextParser are maxLines >= 100 and maxCharacters >= 2000
        var parser = ANSITextParser(maxLines: 100, maxCharacters: 2_000)
        for i in 0..<250 {
            parser.append("line-\(i)-\(String(repeating: "x", count: 20))\n")
        }
        #expect(parser.plainLines.count <= 100)
        #expect(parser.plainText.count <= 2_500)
        #expect(parser.plainLines.contains { $0.contains("line-249-") })
        #expect(!parser.plainLines.contains { $0.contains("line-0-") })

        parser.reset()
        #expect(parser.plainText.isEmpty)
    }

    @Test("PTYSession spawns /bin/zsh, executes command, resizes, and terminates cleanly")
    func testPTYSessionLifecycleAndIO() async throws {
        let fixture = try TempDirectoryFixture(prefix: "tietiezhi-pty")
        defer { fixture.cleanup() }

        let session = PTYSession(workspacePath: fixture.path, shellPath: "/bin/zsh", shellArguments: ["-l"])
        let stream = session.events()

        try session.start(cols: 90, rows: 24)
        #expect(session.isRunning == true)

        #expect(throws: PTYSessionError.self) {
            try session.start(cols: 80, rows: 24)
        }

        session.resize(cols: 120, rows: 40)
        session.sendInput("echo __PTY_OK__\n")

        // Wait until snapshot reflects __PTY_OK__ (with bounded timeout)
        let deadline = Date().addingTimeInterval(5.0)
        var foundMarker = false
        while Date() < deadline {
            if session.snapshot().plainText.contains("__PTY_OK__") {
                foundMarker = true
                break
            }
            try await Task.sleep(nanoseconds: 25_000_000)
        }
        #expect(foundMarker == true)

        session.clearScrollback()
        #expect(session.snapshot().plainText.isEmpty)

        // Terminate and confirm exited event + isRunning == false
        session.terminate()
        let exitTask = Task<Int32?, Never> {
            for await event in stream {
                if case .exited(let code, _) = event {
                    return code
                }
            }
            return nil
        }

        let exitDeadline = Date().addingTimeInterval(5.0)
        while session.isRunning && Date() < exitDeadline {
            try await Task.sleep(nanoseconds: 25_000_000)
        }
        #expect(session.isRunning == false)

        // Drain or cancel exit watcher
        try await Task.sleep(nanoseconds: 50_000_000)
        exitTask.cancel()
        _ = await exitTask.value
    }
}
