import Foundation

/// Markdown-safe stream slicing and inline delimiter stabilization for live streaming prose.
/// Modeled directly on OpenCode's `line_reveal/snap.rs`.
public enum StreamingMarkdownSanitizer {
    private static let tableLongRowBytes = 256

    /// Snaps a target UTF-8 byte offset back to a clean word/character boundary and strips any
    /// dangling bare block markers (`#`, `-`, `1.`, ```` ``` ````, `| ---`) or incomplete
    /// trailing Markdown table rows so live streaming never flashes half-formed block syntax.
    public static func snapStreamPrefix(
        _ text: String,
        targetUTF8Length: Int,
        allowPartialTable: Bool
    ) -> String.Index {
        let bytes = Array(text.utf8)
        let total = bytes.count
        guard total > 0, targetUTF8Length > 0 else { return text.startIndex }

        var n = min(targetUTF8Length, total)
        // Step back onto a valid UTF-8 scalar start boundary.
        while n > 0 && n < total && (bytes[n] & 0xC0) == 0x80 {
            n -= 1
        }

        // For ASCII/Latin text, snap mid-word positions back up to 16 bytes to a word separator.
        // Multi-byte UTF-8 characters (e.g., CJK / emoji) commit cleanly character-by-character.
        if n < total,
           n > 0,
           bytes[n] < 0x80,
           !isASCIIWhitespace(bytes[n]),
           bytes[n - 1] < 0x80 {
            var w = n
            var steps = 0
            while steps < 16 && w > 0 {
                let prev = bytes[w - 1]
                if prev >= 0x80 || isASCIIWordSeparator(prev) {
                    break
                }
                w -= 1
                steps += 1
            }
            if w > 0 && (n - w) < 16 && (bytes[w] & 0xC0) != 0x80 {
                n = w
            }
        }

        // Hold back an incomplete trailing Markdown table row (`| ...` without closing `\n`)
        // until `\n` arrives or `allowPartialTable` releases after the quiet hold timeout.
        if !allowPartialTable && n > 0 {
            let curLS = lastLineStart(in: bytes, before: n)
            if firstNonWhitespaceByte(in: bytes, from: curLS, to: n) == 0x7C /* '|' */
                && (n - curLS) < tableLongRowBytes {
                n = curLS > 0 ? curLS - 1 : 0
            }
        }

        // Strip dangling bare block markers at the trailing line.
        while n > 0 {
            let trimEnd = trimTrailingInlineSpaces(in: bytes, end: n)
            if trimEnd == 0 {
                return text.startIndex
            }
            let ls = lastLineStart(in: bytes, before: trimEnd)
            let lastLine = String(decoding: bytes[ls..<trimEnd], as: UTF8.self)
                .trimmingCharacters(in: .whitespaces)

            let dropIncompleteFirstTableRow: Bool
            if !allowPartialTable && lastLine.hasPrefix("|") && lastLine.utf8.count < tableLongRowBytes {
                if ls == 0 {
                    dropIncompleteFirstTableRow = true
                } else {
                    let prevTrimEnd = trimTrailingInlineSpaces(in: bytes, end: ls - 1)
                    let prevLS = lastLineStart(in: bytes, before: prevTrimEnd)
                    let prevLine = String(decoding: bytes[prevLS..<prevTrimEnd], as: UTF8.self)
                        .trimmingCharacters(in: .whitespaces)
                    dropIncompleteFirstTableRow = !prevLine.hasPrefix("|")
                }
            } else {
                dropIncompleteFirstTableRow = false
            }

            if isBareBlockPrefix(lastLine) || dropIncompleteFirstTableRow {
                if ls == 0 {
                    return text.startIndex
                }
                n = ls - 1
                continue
            }
            break
        }

        return validStringIndex(in: text, utf8Offset: n)
    }

    /// Closes or trims dangling unclosed inline Markdown delimiters (`**`, `~~`, `` ` ``,
    /// `[label](url`) at the live streaming frontier so inline text renders cleanly without
    /// flashing raw syntax characters.
    public static func closeDanglingInlineMarkdown(_ text: String) -> String {
        guard !text.isEmpty else { return text }

        var result = text

        // 1. Track inline code spans, bold (`**`), and strikethrough (`~~`).
        var inInlineCode = false
        var boldOpenCount = 0
        var strikeOpenCount = 0
        let chars = Array(result)
        let count = chars.count
        var i = 0

        while i < count {
            let ch = chars[i]
            if ch == "\\" && i + 1 < count {
                i += 2
                continue
            }
            if ch == "`" {
                // Count consecutive backticks; ignore triple-backtick fences here.
                var run = 1
                while i + run < count && chars[i + run] == "`" {
                    run += 1
                }
                if run == 1 {
                    inInlineCode.toggle()
                }
                i += run
                continue
            }
            if !inInlineCode {
                if ch == "*" && i + 1 < count && chars[i + 1] == "*" {
                    boldOpenCount += 1
                    i += 2
                    continue
                }
                if ch == "~" && i + 1 < count && chars[i + 1] == "~" {
                    strikeOpenCount += 1
                    i += 2
                    continue
                }
            }
            i += 1
        }

        // 2. If currently inside an unclosed inline code span, trim bare trailing `` ` `` or close it.
        if inInlineCode {
            if result.hasSuffix("`") {
                result.removeLast()
            } else {
                result.append("`")
            }
            return result
        }

        // 3. Handle trailing incomplete link `[label](partial-url` (no closing `)` on the tail).
        if let openLinkIdx = findDanglingLinkRange(in: result) {
            let label = String(result[openLinkIdx.labelRange])
            result.replaceSubrange(openLinkIdx.fullRange, with: label)
        }

        // 4. Close or trim unclosed `**` / `~~`.
        if strikeOpenCount % 2 == 1 {
            if result.hasSuffix("~~") {
                result.removeLast(2)
            } else {
                result.append("~~")
            }
        }
        if boldOpenCount % 2 == 1 {
            if result.hasSuffix("**") {
                result.removeLast(2)
            } else {
                result.append("**")
            }
        }

        return result
    }

    // MARK: - Private Helpers

    private static func isASCIIWhitespace(_ byte: UInt8) -> Bool {
        byte == 0x20 || byte == 0x09 || byte == 0x0A || byte == 0x0D
    }

    private static func isASCIIWordSeparator(_ byte: UInt8) -> Bool {
        if isASCIIWhitespace(byte) { return true }
        switch byte {
        case 0x2F, 0x5C, 0x2D, 0x2C, 0x2E, 0x3B, 0x3A, 0x21, 0x3F,
             0x28, 0x29, 0x5B, 0x5D, 0x7B, 0x7D, 0x22, 0x27, 0x60:
            return true
        default:
            return false
        }
    }

    private static func lastLineStart(in bytes: [UInt8], before end: Int) -> Int {
        var idx = end
        while idx > 0 {
            idx -= 1
            if bytes[idx] == 0x0A /* '\n' */ {
                return idx + 1
            }
        }
        return 0
    }

    private static func trimTrailingInlineSpaces(in bytes: [UInt8], end: Int) -> Int {
        var idx = end
        while idx > 0 && (bytes[idx - 1] == 0x20 || bytes[idx - 1] == 0x09) {
            idx -= 1
        }
        return idx
    }

    private static func firstNonWhitespaceByte(in bytes: [UInt8], from start: Int, to end: Int) -> UInt8? {
        var idx = start
        while idx < end {
            let b = bytes[idx]
            if b != 0x20 && b != 0x09 {
                return b
            }
            idx += 1
        }
        return nil
    }

    private static func isBareBlockPrefix(_ line: String) -> Bool {
        if line.isEmpty { return true }
        let utf8 = line.utf8
        if utf8.allSatisfy({ $0 == 0x23 /* '#' */ }) { return true }
        if utf8.allSatisfy({ $0 == 0x60 /* '`' */ }) { return true }
        if utf8.allSatisfy({ $0 == 0x7E /* '~' */ }) { return true }

        switch line {
        case "-", "*", "+", ">", "|", "---", "***", "___":
            return true
        default:
            break
        }

        // Bare ordered list marker like "1." or "12)"
        let stem: Substring
        if line.hasSuffix(".") || line.hasSuffix(")") {
            stem = line.dropLast()
        } else {
            stem = line[...]
        }
        if !stem.isEmpty && stem.utf8.count <= 4 && stem.utf8.allSatisfy({ $0 >= 0x30 && $0 <= 0x39 }) {
            return true
        }

        // Table delimiter-only row like `| --- | :---: |`
        if line.hasPrefix("|")
            && utf8.allSatisfy({ $0 == 0x7C || $0 == 0x2D || $0 == 0x3A || $0 == 0x20 }) {
            return true
        }

        // Opening code fence with language tag and no content lines yet (e.g., ```swift)
        if (line.hasPrefix("```") || line.hasPrefix("~~~")) && !line.contains(" ") {
            return true
        }

        return false
    }

    private static func validStringIndex(in text: String, utf8Offset: Int) -> String.Index {
        let clamped = min(max(0, utf8Offset), text.utf8.count)
        guard clamped > 0 else { return text.startIndex }
        guard clamped < text.utf8.count else { return text.endIndex }

        var utf8Idx = text.utf8.index(text.utf8.startIndex, offsetBy: clamped)
        while utf8Idx > text.utf8.startIndex {
            if let charIdx = utf8Idx.samePosition(in: text) {
                return charIdx
            }
            utf8Idx = text.utf8.index(before: utf8Idx)
        }
        return text.startIndex
    }

    private static func findDanglingLinkRange(
        in text: String
    ) -> (fullRange: Range<String.Index>, labelRange: Range<String.Index>)? {
        // Check only the trailing line so completed links earlier in the paragraph are untouched.
        let lineStart = text.lastIndex(of: "\n").map { text.index(after: $0) } ?? text.startIndex
        let tail = text[lineStart...]
        guard let mid = tail.range(of: "](", options: .backwards) else { return nil }
        // If there is already a closing `)` after `](`, the link is complete.
        if tail[mid.upperBound...].contains(")") {
            return nil
        }
        // Find matching `[` before `](`.
        guard let openBracket = tail[..<mid.lowerBound].lastIndex(of: "[") else { return nil }
        let labelStart = text.index(after: openBracket)
        guard labelStart <= mid.lowerBound else { return nil }
        return (openBracket..<text.endIndex, labelStart..<mid.lowerBound)
    }
}

/// Result of one causal adaptive drip step.
public struct DripStepResult: Equatable, Sendable {
    public let displayedText: String
    public let shownUTF8: Int
    public let newlyRevealedCharCount: Int
    public let isActive: Bool

    public init(
        displayedText: String,
        shownUTF8: Int,
        newlyRevealedCharCount: Int,
        isActive: Bool
    ) {
        self.displayedText = displayedText
        self.shownUTF8 = shownUTF8
        self.newlyRevealedCharCount = newlyRevealedCharCount
        self.isActive = isActive
    }
}

/// Continuous leaky-bucket Causal Adaptive Drip state machine for streaming assistant text.
///
/// Smooths bursty 32ms–150ms SSE delta batches into steady per-frame flow:
/// - Strictly causal (`shownUTF8 <= arrived`) and monotonic unless text resets/shrinks.
/// - Markdown-safe via ``StreamingMarkdownSanitizer``.
/// - Drains buffered bytes linearly over 90ms once streaming ends or after a >250ms stall.
/// - Modeled directly on OpenCode's `line_reveal/drip.rs`.
public struct AdaptiveTextDrip: Sendable {
    public static let drainDuration: Double = 0.09
    public static let stallSnapSeconds: Double = 0.25
    public static let tableHoldMaxSeconds: Double = 0.18
    public static let maxStreamDt: Double = 0.14

    private enum Phase: Equatable, Sendable {
        case streaming
        case holdingTable(releaseAt: Double)
        case draining(startedAt: Double, fromUTF8: Int)
        case done
    }

    private var phase: Phase = .streaming
    private var cursor: Double = 0.0
    private var rate: Double = 140.0
    private var arrRate: Double = 140.0
    private var emaBatchDt: Double = 0.065
    private var lastLen: Int = 0
    private var lastArrival: Double = 0.0
    private var lastTick: Double = 0.0
    private var shownUTF8: Int = 0
    private var hasInitialized: Bool = false

    public init() {}

    public mutating func reset() {
        phase = .streaming
        cursor = 0.0
        rate = 140.0
        arrRate = 140.0
        emaBatchDt = 0.065
        lastLen = 0
        lastArrival = 0.0
        lastTick = 0.0
        shownUTF8 = 0
        hasInitialized = false
    }

    public mutating func step(
        fullText: String,
        isLive: Bool,
        now: Double,
        reduceMotion: Bool = false
    ) -> DripStepResult {
        let len = fullText.utf8.count
        let prevShownUTF8 = shownUTF8

        if len == 0 {
            reset()
            phase = isLive ? .streaming : .done
            return DripStepResult(displayedText: "", shownUTF8: 0, newlyRevealedCharCount: 0, isActive: false)
        }

        // Immediate snap on Reduce Motion or text reset/shrink (e.g. new run or conversation switch).
        if reduceMotion || len < lastLen {
            let added = len > prevShownUTF8
                ? charCountDelta(in: fullText, fromUTF8: min(prevShownUTF8, len), toUTF8: len)
                : 0
            snapToEnd(len: len, now: now, isLive: isLive)
            return DripStepResult(
                displayedText: fullText,
                shownUTF8: len,
                newlyRevealedCharCount: reduceMotion ? 0 : added,
                isActive: false
            )
        }

        // First non-empty arrival for this drip instance.
        if !hasInitialized {
            hasInitialized = true
            lastLen = len
            lastArrival = now
            lastTick = now
            if !isLive || len > 256 {
                snapToEnd(len: len, now: now, isLive: isLive)
                return DripStepResult(
                    displayedText: fullText,
                    shownUTF8: len,
                    newlyRevealedCharCount: 0,
                    isActive: false
                )
            }
            let initRate = min(420.0, max(90.0, Double(len) / 0.08))
            rate = initRate
            arrRate = initRate
            cursor = 0.0
            shownUTF8 = 0
            phase = .streaming
        }

        let isDrainingNow: Bool
        if case .draining = phase {
            isDrainingNow = true
        } else {
            isDrainingNow = false
        }

        let wasBehind = (phase == .streaming && cursor < Double(lastLen))
            || (isDrainingNow && shownUTF8 < lastLen)
        let stalled = wasBehind && (now - lastTick) > Self.stallSnapSeconds

        // Record new chunk arrival and update EMA arrival velocity & batch cadence.
        if len > lastLen {
            let added = Double(len - lastLen)
            let gap = min(0.35, max(0.016, now - lastArrival))
            let instRate = min(2400.0, max(24.0, added / gap))
            let weight = 1.0 - exp(-gap / 0.28)
            arrRate += (instRate - arrRate) * weight
            emaBatchDt = emaBatchDt * 0.65 + gap * 0.35
            lastArrival = now
            lastLen = len
        }

        // Update phase transitions.
        if stalled && shownUTF8 < len {
            phase = .draining(startedAt: now, fromUTF8: shownUTF8)
        } else {
            switch (phase, isLive) {
            case (.draining(let startedAt, let fromUTF8), _) where shownUTF8 < len:
                phase = .draining(startedAt: startedAt, fromUTF8: fromUTF8)
            case (_, true):
                phase = .streaming
            case (.streaming, false) where shownUTF8 < len,
                 (.holdingTable, false) where shownUTF8 < len:
                phase = .draining(startedAt: now, fromUTF8: shownUTF8)
            default:
                phase = isLive ? .streaming : .done
            }
        }

        let rawDt = now - lastTick
        let dt = wasBehind
            ? min(Self.maxStreamDt, max(0.0, rawDt))
            : (rawDt > 0.0 ? min(Self.maxStreamDt, rawDt) : (1.0 / 60.0))
        lastTick = now

        let targetUTF8: Int
        switch phase {
        case .streaming, .holdingTable:
            if cursor < Double(len) {
                advanceStreaming(len: len, now: now, dt: dt)
            }
            targetUTF8 = Int(floor(cursor))

        case .draining(let startedAt, let fromUTF8):
            if now >= startedAt + Self.drainDuration {
                cursor = Double(len)
                targetUTF8 = len
            } else {
                let progress = min(1.0, max(0.0, (now - startedAt) / Self.drainDuration))
                let nextCursor = Double(fromUTF8) + Double(max(0, len - fromUTF8)) * progress
                cursor = min(Double(len), max(cursor, nextCursor))
                targetUTF8 = Int(floor(cursor))
            }

        case .done:
            cursor = Double(len)
            targetUTF8 = len
        }

        let quietRelease = targetUTF8 >= len && (now - lastArrival) >= Self.tableHoldMaxSeconds
        let drainingPhase: Bool
        if case .draining = phase {
            drainingPhase = true
        } else {
            drainingPhase = false
        }

        let snappedIndex: String.Index
        if targetUTF8 >= len && (drainingPhase || phase == .done) {
            phase = isLive ? .streaming : .done
            snappedIndex = fullText.endIndex
        } else {
            let candidate = StreamingMarkdownSanitizer.snapStreamPrefix(
                fullText,
                targetUTF8Length: targetUTF8,
                allowPartialTable: quietRelease || drainingPhase
            )
            let candidateUTF8 = fullText.utf8.distance(from: fullText.startIndex, to: candidate)
            let monotonicUTF8 = max(candidateUTF8, min(shownUTF8, len))
            snappedIndex = monotonicUTF8 == candidateUTF8
                ? candidate
                : validUTF8Index(in: fullText, utf8Offset: monotonicUTF8)
        }

        let newShownUTF8 = fullText.utf8.distance(from: fullText.startIndex, to: snappedIndex)

        // Detect partial table row hold so caller knows to wake again once the hold window elapses.
        if phase == .streaming && targetUTF8 >= len && !quietRelease {
            let fullWithTable = StreamingMarkdownSanitizer.snapStreamPrefix(
                fullText,
                targetUTF8Length: len,
                allowPartialTable: true
            )
            let fullWithTableUTF8 = fullText.utf8.distance(from: fullText.startIndex, to: fullWithTable)
            if newShownUTF8 < fullWithTableUTF8 {
                phase = .holdingTable(releaseAt: lastArrival + Self.tableHoldMaxSeconds)
            }
        }

        shownUTF8 = newShownUTF8
        if shownUTF8 >= len {
            phase = isLive ? .streaming : .done
        }

        let displayed = snappedIndex == fullText.endIndex
            ? fullText
            : String(fullText[..<snappedIndex])

        let newlyRevealed = newShownUTF8 > prevShownUTF8
            ? charCountDelta(in: fullText, fromUTF8: prevShownUTF8, toUTF8: newShownUTF8)
            : 0

        let isActive: Bool
        switch phase {
        case .streaming:
            isActive = shownUTF8 < len || cursor < Double(len)
        case .holdingTable, .draining:
            isActive = true
        case .done:
            isActive = false
        }

        return DripStepResult(
            displayedText: displayed,
            shownUTF8: shownUTF8,
            newlyRevealedCharCount: newlyRevealed,
            isActive: isActive
        )
    }

    // MARK: - Leaky-Bucket Velocity Integration (OpenCode drip.rs)

    private mutating func advanceStreaming(len: Int, now: Double, dt: Double) {
        let quietThreshold = emaBatchDt * 1.25
        let dtPost = min(max(0.0, dt), max(0.0, (now - lastArrival) - quietThreshold))
        if dtPost > 0.0 {
            arrRate = max(24.0, arrRate * exp(-dtPost / 0.45))
        }

        let backlog = Double(len) - cursor
        let tau = min(0.260, max(0.075, emaBatchDt * 1.45))
        let cDes = arrRate * min(0.140, max(0.025, emaBatchDt * 0.65))

        let vTarget: Double
        if backlog >= cDes {
            vTarget = arrRate + (backlog - cDes) / tau
        } else {
            vTarget = max(arrRate * (backlog / max(cDes, 8.0)), backlog / tau, 18.0)
        }

        let smoothTau = vTarget > rate ? 0.065 : 0.140
        let alpha = dt > 0.0 ? (1.0 - exp(-dt / smoothTau)) : 0.0
        rate += (vTarget - rate) * alpha

        if dt > 0.0 {
            cursor = min(Double(len), cursor + rate * dt)
        }
    }

    private mutating func snapToEnd(len: Int, now: Double, isLive: Bool) {
        hasInitialized = true
        cursor = Double(len)
        shownUTF8 = len
        lastLen = len
        lastArrival = now
        lastTick = now
        phase = isLive ? .streaming : .done
    }

    private func validUTF8Index(in text: String, utf8Offset: Int) -> String.Index {
        let clamped = min(max(0, utf8Offset), text.utf8.count)
        guard clamped > 0 else { return text.startIndex }
        guard clamped < text.utf8.count else { return text.endIndex }
        var utf8Idx = text.utf8.index(text.utf8.startIndex, offsetBy: clamped)
        while utf8Idx > text.utf8.startIndex {
            if let charIdx = utf8Idx.samePosition(in: text) {
                return charIdx
            }
            utf8Idx = text.utf8.index(before: utf8Idx)
        }
        return text.startIndex
    }

    private func charCountDelta(in text: String, fromUTF8: Int, toUTF8: Int) -> Int {
        guard toUTF8 > fromUTF8 else { return 0 }
        let startIdx = validUTF8Index(in: text, utf8Offset: fromUTF8)
        let endIdx = validUTF8Index(in: text, utf8Offset: toUTF8)
        guard endIdx > startIdx else { return 0 }
        return text[startIdx..<endIdx].count
    }
}
