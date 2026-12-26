import Foundation
import SwiftUI

public struct ANSISegment: Sendable, Equatable {
    public var text: String
    public var foregroundColorCode: Int?
    public var rgbForeground: (Int, Int, Int)?
    public var isBold: Bool

    public init(
        text: String,
        foregroundColorCode: Int? = nil,
        rgbForeground: (Int, Int, Int)? = nil,
        isBold: Bool = false
    ) {
        self.text = text
        self.foregroundColorCode = foregroundColorCode
        self.rgbForeground = rgbForeground
        self.isBold = isBold
    }

    public static func == (lhs: ANSISegment, rhs: ANSISegment) -> Bool {
        lhs.text == rhs.text &&
            lhs.foregroundColorCode == rhs.foregroundColorCode &&
            lhs.isBold == rhs.isBold &&
            lhs.rgbForeground?.0 == rhs.rgbForeground?.0 &&
            lhs.rgbForeground?.1 == rhs.rgbForeground?.1 &&
            lhs.rgbForeground?.2 == rhs.rgbForeground?.2
    }
}

public struct ANSITextParser: Sendable {
    public let maxLines: Int
    public let maxCharacters: Int

    private struct StyledChar: Sendable {
        var char: Character
        var fgCode: Int?
        var rgbFG: (Int, Int, Int)?
        var bold: Bool
    }

    private enum ParseMode: Sendable {
        case normal
        case escape
        case csi(String)
        case osc(sawEscape: Bool)
    }

    private var lines: [[StyledChar]] = [[]]
    private var cursorColumn: Int = 0
    private var currentFGCode: Int?
    private var currentRGBFG: (Int, Int, Int)?
    private var currentBold: Bool = false
    private var mode: ParseMode = .normal
    private var totalCharacters: Int = 0

    public init(maxLines: Int = 4_000, maxCharacters: Int = 50_000) {
        self.maxLines = max(100, maxLines)
        self.maxCharacters = max(2_000, maxCharacters)
    }

    public static func stripANSI(_ input: String) -> String {
        var parser = ANSITextParser()
        parser.append(input)
        return parser.plainText
    }

    public mutating func reset() {
        lines = [[]]
        cursorColumn = 0
        currentFGCode = nil
        currentRGBFG = nil
        currentBold = false
        mode = .normal
        totalCharacters = 0
    }

    public mutating func append(_ chunk: String) {
        for scalar in chunk.unicodeScalars {
            processScalar(scalar)
        }
        enforceBounds()
    }

    public var plainLines: [String] {
        lines.map { line in
            String(line.map(\.char))
        }
    }

    public var plainText: String {
        plainLines.joined(separator: "\n")
    }

    public func makeAttributedString(baseFont: Font = .system(size: 12, design: .monospaced)) -> AttributedString {
        var result = AttributedString()
        for (lineIdx, line) in lines.enumerated() {
            if lineIdx > 0 {
                result.append(AttributedString("\n"))
            }
            var runText = ""
            var runFG: Int? = line.first?.fgCode
            var runRGB: (Int, Int, Int)? = line.first?.rgbFG
            var runBold: Bool = line.first?.bold ?? false

            func flushRun() {
                guard !runText.isEmpty else { return }
                var attr = AttributedString(runText)
                attr.font = runBold ? baseFont.bold() : baseFont
                if let color = Self.swiftUIColor(code: runFG, rgb: runRGB) {
                    attr.foregroundColor = color
                }
                result.append(attr)
                runText = ""
            }

            for sc in line {
                let sameStyle = sc.fgCode == runFG &&
                    sc.bold == runBold &&
                    sc.rgbFG?.0 == runRGB?.0 &&
                    sc.rgbFG?.1 == runRGB?.1 &&
                    sc.rgbFG?.2 == runRGB?.2
                if !sameStyle {
                    flushRun()
                    runFG = sc.fgCode
                    runRGB = sc.rgbFG
                    runBold = sc.bold
                }
                runText.append(sc.char)
            }
            flushRun()
        }
        return result
    }

    // MARK: - State Machine

    private mutating func processScalar(_ scalar: UnicodeScalar) {
        switch mode {
        case .normal:
            switch scalar.value {
            case 0x1B: // ESC
                mode = .escape
            case 0x0A: // LF
                lines.append([])
                cursorColumn = 0
                totalCharacters += 1
            case 0x0D: // CR
                cursorColumn = 0
            case 0x08: // BS
                if cursorColumn > 0 {
                    cursorColumn -= 1
                }
            case 0x09: // TAB
                for _ in 0..<4 {
                    writeCharacter(" ")
                }
            case 0x00...0x1F, 0x7F:
                break
            default:
                writeCharacter(Character(scalar))
            }

        case .escape:
            switch scalar.value {
            case 0x5B: // '[' -> CSI
                mode = .csi("")
            case 0x5D: // ']' -> OSC
                mode = .osc(sawEscape: false)
            default:
                mode = .normal
            }

        case .csi(var params):
            if scalar.value >= 0x40 && scalar.value <= 0x7E {
                handleCSI(params: params, finalByte: Character(scalar))
                mode = .normal
            } else {
                if params.count < 64 {
                    params.unicodeScalars.append(scalar)
                }
                mode = .csi(params)
            }

        case .osc(let sawEscape):
            if scalar.value == 0x07 { // BEL
                mode = .normal
            } else if sawEscape && scalar.value == 0x5C { // ST '\'
                mode = .normal
            } else {
                mode = .osc(sawEscape: scalar.value == 0x1B)
            }
        }
    }

    private mutating func writeCharacter(_ ch: Character) {
        let styled = StyledChar(char: ch, fgCode: currentFGCode, rgbFG: currentRGBFG, bold: currentBold)
        let rowIdx = lines.count - 1
        if cursorColumn < lines[rowIdx].count {
            lines[rowIdx][cursorColumn] = styled
        } else {
            while lines[rowIdx].count < cursorColumn {
                lines[rowIdx].append(StyledChar(char: " ", fgCode: nil, rgbFG: nil, bold: false))
                totalCharacters += 1
            }
            lines[rowIdx].append(styled)
            totalCharacters += 1
        }
        cursorColumn += 1
    }

    private mutating func handleCSI(params: String, finalByte: Character) {
        switch finalByte {
        case "m":
            applySGR(params)
        case "K":
            let code = Int(params.trimmingCharacters(in: CharacterSet.decimalDigits.inverted)) ?? 0
            let rowIdx = lines.count - 1
            if code == 0 {
                if cursorColumn < lines[rowIdx].count {
                    let removed = lines[rowIdx].count - cursorColumn
                    lines[rowIdx].removeSubrange(cursorColumn..<lines[rowIdx].count)
                    totalCharacters = max(0, totalCharacters - removed)
                }
            } else if code == 2 {
                totalCharacters = max(0, totalCharacters - lines[rowIdx].count)
                lines[rowIdx].removeAll(keepingCapacity: true)
                cursorColumn = 0
            }
        case "J":
            let code = Int(params.trimmingCharacters(in: CharacterSet.decimalDigits.inverted)) ?? 0
            if code == 2 || code == 3 {
                lines = [[]]
                cursorColumn = 0
                totalCharacters = 0
            }
        case "G":
            let col = min(maxCharacters, max(1, Int(params) ?? 1))
            cursorColumn = col - 1
        case "C":
            let count = min(1024, max(1, Int(params) ?? 1))
            cursorColumn = min(maxCharacters, cursorColumn + count)
        case "D":
            let count = min(1024, max(1, Int(params) ?? 1))
            cursorColumn = max(0, cursorColumn - count)
        default:
            break
        }
    }

    private mutating func applySGR(_ params: String) {
        if params.isEmpty {
            currentFGCode = nil
            currentRGBFG = nil
            currentBold = false
            return
        }
        let parts = params.split(separator: ";").compactMap { Int($0) }
        if parts.isEmpty {
            currentFGCode = nil
            currentRGBFG = nil
            currentBold = false
            return
        }

        var idx = 0
        while idx < parts.count {
            let code = parts[idx]
            switch code {
            case 0:
                currentFGCode = nil
                currentRGBFG = nil
                currentBold = false
            case 1:
                currentBold = true
            case 22:
                currentBold = false
            case 30...37, 90...97:
                currentFGCode = code
                currentRGBFG = nil
            case 39:
                currentFGCode = nil
                currentRGBFG = nil
            case 38:
                if idx + 2 < parts.count, parts[idx + 1] == 5 {
                    currentFGCode = 1000 + parts[idx + 2]
                    currentRGBFG = nil
                    idx += 2
                } else if idx + 4 < parts.count, parts[idx + 1] == 2 {
                    currentRGBFG = (parts[idx + 2], parts[idx + 3], parts[idx + 4])
                    currentFGCode = nil
                    idx += 4
                }
            default:
                break
            }
            idx += 1
        }
    }

    private mutating func enforceBounds() {
        while lines.count > maxLines {
            let removed = lines.removeFirst()
            totalCharacters = max(0, totalCharacters - removed.count - 1)
        }
        while totalCharacters > maxCharacters && lines.count > 1 {
            let removed = lines.removeFirst()
            totalCharacters = max(0, totalCharacters - removed.count - 1)
        }
        if lines.count == 1 && lines[0].count > maxCharacters {
            let excess = lines[0].count - maxCharacters
            lines[0].removeFirst(excess)
            cursorColumn = max(0, cursorColumn - excess)
            totalCharacters = lines[0].count
        }
    }

    private static func swiftUIColor(code: Int?, rgb: (Int, Int, Int)?) -> Color? {
        if let rgb {
            return Color(
                red: Double(max(0, min(255, rgb.0))) / 255.0,
                green: Double(max(0, min(255, rgb.1))) / 255.0,
                blue: Double(max(0, min(255, rgb.2))) / 255.0
            )
        }
        guard let code else { return nil }
        switch code {
        case 30: return .black
        case 31: return .red
        case 32: return .green
        case 33: return .yellow
        case 34: return .blue
        case 35: return .purple
        case 36: return .cyan
        case 37: return .primary
        case 90: return .gray
        case 91: return Color(red: 1.0, green: 0.4, blue: 0.4)
        case 92: return Color(red: 0.4, green: 0.95, blue: 0.55)
        case 93: return Color(red: 1.0, green: 0.9, blue: 0.4)
        case 94: return Color(red: 0.45, green: 0.7, blue: 1.0)
        case 95: return Color(red: 0.9, green: 0.55, blue: 1.0)
        case 96: return Color(red: 0.4, green: 0.95, blue: 0.95)
        case 97: return .white
        case 1000...1255:
            let n = code - 1000
            if n < 16 {
                return swiftUIColor(code: n < 8 ? 30 + n : 90 + (n - 8), rgb: nil)
            } else if n >= 232 {
                let gray = Double((n - 232) * 10 + 8) / 255.0
                return Color(red: gray, green: gray, blue: gray)
            } else {
                let idx = n - 16
                let r = (idx / 36) * 51
                let g = ((idx % 36) / 6) * 51
                let b = (idx % 6) * 51
                return Color(red: Double(r) / 255.0, green: Double(g) / 255.0, blue: Double(b) / 255.0)
            }
        default:
            return nil
        }
    }
}
