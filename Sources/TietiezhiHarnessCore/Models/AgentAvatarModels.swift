import Foundation

// MARK: - Modular Tietiezhi Octopus Avatar System (750,000 Combinations)

public struct OctopusPaletteRGB: Sendable, Equatable, Hashable {
    public let r: Double
    public let g: Double
    public let b: Double

    public init(_ r: Double, _ g: Double, _ b: Double) {
        self.r = r
        self.g = g
        self.b = b
    }
}

public struct OctopusColorPalette: Sendable, Equatable, Hashable {
    public let top: OctopusPaletteRGB
    public let bottom: OctopusPaletteRGB
    public let shade: OctopusPaletteRGB
    public let foldHighlight: OctopusPaletteRGB
    public let outline: OctopusPaletteRGB
    public let cheek: OctopusPaletteRGB
    public let accent: OctopusPaletteRGB
    public let accentDark: OctopusPaletteRGB
}

public enum OctopusBodyColor: String, Sendable, Codable, Equatable, Hashable, CaseIterable, Identifiable {
    case mint
    case sky
    case lavender
    case peach
    case sakura
    case lemon

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .mint: return "薄荷青"
        case .sky: return "天空蓝"
        case .lavender: return "芋泥紫"
        case .peach: return "暖杏橙"
        case .sakura: return "樱花粉"
        case .lemon: return "奶油黄"
        }
    }

    public var palette: OctopusColorPalette {
        switch self {
        case .mint:
            return OctopusColorPalette(
                top: .init(0.69, 0.94, 0.90),
                bottom: .init(0.45, 0.80, 0.77),
                shade: .init(0.35, 0.70, 0.68),
                foldHighlight: .init(0.86, 0.98, 0.96),
                outline: .init(0.11, 0.34, 0.38),
                cheek: .init(0.96, 0.56, 0.49),
                accent: .init(0.96, 0.61, 0.27),
                accentDark: .init(0.79, 0.40, 0.14)
            )
        case .sky:
            return OctopusColorPalette(
                top: .init(0.68, 0.89, 0.99),
                bottom: .init(0.44, 0.74, 0.93),
                shade: .init(0.34, 0.62, 0.84),
                foldHighlight: .init(0.87, 0.96, 1.00),
                outline: .init(0.11, 0.30, 0.44),
                cheek: .init(0.97, 0.57, 0.56),
                accent: .init(0.96, 0.63, 0.26),
                accentDark: .init(0.78, 0.42, 0.14)
            )
        case .lavender:
            return OctopusColorPalette(
                top: .init(0.84, 0.79, 0.99),
                bottom: .init(0.66, 0.58, 0.92),
                shade: .init(0.55, 0.47, 0.82),
                foldHighlight: .init(0.94, 0.91, 1.00),
                outline: .init(0.24, 0.18, 0.44),
                cheek: .init(0.97, 0.57, 0.65),
                accent: .init(0.97, 0.64, 0.27),
                accentDark: .init(0.79, 0.43, 0.15)
            )
        case .peach:
            return OctopusColorPalette(
                top: .init(1.00, 0.85, 0.69),
                bottom: .init(0.96, 0.67, 0.44),
                shade: .init(0.87, 0.55, 0.32),
                foldHighlight: .init(1.00, 0.94, 0.86),
                outline: .init(0.43, 0.24, 0.12),
                cheek: .init(0.95, 0.47, 0.42),
                accent: .init(0.26, 0.72, 0.70),
                accentDark: .init(0.16, 0.52, 0.52)
            )
        case .sakura:
            return OctopusColorPalette(
                top: .init(1.00, 0.80, 0.87),
                bottom: .init(0.95, 0.58, 0.71),
                shade: .init(0.85, 0.46, 0.60),
                foldHighlight: .init(1.00, 0.92, 0.95),
                outline: .init(0.44, 0.16, 0.27),
                cheek: .init(0.96, 0.43, 0.52),
                accent: .init(0.97, 0.67, 0.28),
                accentDark: .init(0.78, 0.45, 0.15)
            )
        case .lemon:
            return OctopusColorPalette(
                top: .init(1.00, 0.95, 0.68),
                bottom: .init(0.95, 0.82, 0.40),
                shade: .init(0.85, 0.70, 0.28),
                foldHighlight: .init(1.00, 0.98, 0.86),
                outline: .init(0.40, 0.30, 0.09),
                cheek: .init(0.96, 0.55, 0.44),
                accent: .init(0.25, 0.71, 0.69),
                accentDark: .init(0.15, 0.52, 0.51)
            )
        }
    }
}

public enum OctopusExpression: String, Sendable, Codable, Equatable, Hashable, CaseIterable, Identifiable {
    case happy
    case gentle
    case focused
    case wink
    case curious

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .happy: return "元气笑"
        case .gentle: return "温柔笑"
        case .focused: return "专注"
        case .wink: return "眨眼"
        case .curious: return "好奇"
        }
    }
}

public enum OctopusHeadwear: String, Sendable, Codable, Equatable, Hashable, CaseIterable, Identifiable {
    case none
    case paperPlane = "paper_plane"
    case hardHat = "hard_hat"
    case safariHat = "safari_hat"
    case mailCap = "mail_cap"
    case gradCap = "grad_cap"
    case wizardHat = "wizard_hat"
    case headphones
    case antenna
    case crown

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .none: return "无"
        case .paperPlane: return "折纸飞机"
        case .hardHat: return "安全帽"
        case .safariHat: return "探险帽"
        case .mailCap: return "邮差帽"
        case .gradCap: return "博士帽"
        case .wizardHat: return "魔法帽"
        case .headphones: return "头戴耳机"
        case .antenna: return "星际天线"
        case .crown: return "小皇冠"
        }
    }
}

public enum OctopusEyewear: String, Sendable, Codable, Equatable, Hashable, CaseIterable, Identifiable {
    case none
    case roundGlasses = "round_glasses"
    case sunglasses
    case goggles
    case monocle

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .none: return "无"
        case .roundGlasses: return "圆框眼镜"
        case .sunglasses: return "酷墨镜"
        case .goggles: return "护目镜"
        case .monocle: return "单片镜"
        }
    }
}

public enum OctopusNeckwear: String, Sendable, Codable, Equatable, Hashable, CaseIterable, Identifiable {
    case none
    case bowtie
    case tie
    case collar
    case scarf

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .none: return "无"
        case .bowtie: return "暖橙领结"
        case .tie: return "小领带"
        case .collar: return "宇航项圈"
        case .scarf: return "小围巾"
        }
    }
}

public enum OctopusLeftProp: String, Sendable, Codable, Equatable, Hashable, CaseIterable, Identifiable {
    case none
    case pen
    case wrench
    case magnifier
    case clock
    case wand
    case shield
    case coffee
    case stickyNotes = "sticky_notes"
    case star

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .none: return "无"
        case .pen: return "画笔"
        case .wrench: return "扳手"
        case .magnifier: return "放大镜"
        case .clock: return "小闹钟"
        case .wand: return "魔法棒"
        case .shield: return "盾牌"
        case .coffee: return "咖啡杯"
        case .stickyNotes: return "便签叠"
        case .star: return "小星星"
        }
    }
}

public enum OctopusRightProp: String, Sendable, Codable, Equatable, Hashable, CaseIterable, Identifiable {
    case none
    case stickyNote = "sticky_note"
    case gear
    case clipboard
    case compass
    case folder
    case envelope
    case book
    case codeCard = "code_card"
    case star

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .none: return "无"
        case .stickyNote: return "贴贴纸"
        case .gear: return "齿轮方块"
        case .clipboard: return "清单板"
        case .compass: return "指南针"
        case .folder: return "文件夹"
        case .envelope: return "火漆信封"
        case .book: return "书本"
        case .codeCard: return "代码牌"
        case .star: return "小星星"
        }
    }
}

public struct OctopusAvatarRecipe: Sendable, Codable, Equatable, Hashable {
    public static let encodingPrefix = "octo:v1:"

    public var bodyColor: OctopusBodyColor
    public var expression: OctopusExpression
    public var headwear: OctopusHeadwear
    public var eyewear: OctopusEyewear
    public var neckwear: OctopusNeckwear
    public var leftProp: OctopusLeftProp
    public var rightProp: OctopusRightProp

    public init(
        bodyColor: OctopusBodyColor = .mint,
        expression: OctopusExpression = .happy,
        headwear: OctopusHeadwear = .none,
        eyewear: OctopusEyewear = .none,
        neckwear: OctopusNeckwear = .none,
        leftProp: OctopusLeftProp = .none,
        rightProp: OctopusRightProp = .none
    ) {
        self.bodyColor = bodyColor
        self.expression = expression
        self.headwear = headwear
        self.eyewear = eyewear
        self.neckwear = neckwear
        self.leftProp = leftProp
        self.rightProp = rightProp
    }

    /// Total combinatorial space: 6 × 5 × 10 × 5 × 5 × 10 × 10 = 750,000 unique octopuses.
    public static let totalCombinationCount: Int =
        OctopusBodyColor.allCases.count
        * OctopusExpression.allCases.count
        * OctopusHeadwear.allCases.count
        * OctopusEyewear.allCases.count
        * OctopusNeckwear.allCases.count
        * OctopusLeftProp.allCases.count
        * OctopusRightProp.allCases.count

    public var encodedID: String {
        "\(Self.encodingPrefix)\(bodyColor.rawValue):\(expression.rawValue):\(headwear.rawValue):\(eyewear.rawValue):\(neckwear.rawValue):\(leftProp.rawValue):\(rightProp.rawValue)"
    }

    public init?(encodedID: String) {
        let trimmed = encodedID.trimmingCharacters(in: .whitespacesAndNewlines)
        if let preset = AgentAvatarPreset(rawValue: trimmed) {
            self = preset.recipe
            return
        }
        guard trimmed.hasPrefix(Self.encodingPrefix) else { return nil }
        let payload = String(trimmed.dropFirst(Self.encodingPrefix.count))
        let parts = payload.split(separator: ":", omittingEmptySubsequences: false).map(String.init)
        guard parts.count == 7,
              let color = OctopusBodyColor(rawValue: parts[0]),
              let expr = OctopusExpression(rawValue: parts[1]),
              let hat = OctopusHeadwear(rawValue: parts[2]),
              let eye = OctopusEyewear(rawValue: parts[3]),
              let neck = OctopusNeckwear(rawValue: parts[4]),
              let left = OctopusLeftProp(rawValue: parts[5]),
              let right = OctopusRightProp(rawValue: parts[6]) else {
            return nil
        }
        self.init(
            bodyColor: color,
            expression: expr,
            headwear: hat,
            eyewear: eye,
            neckwear: neck,
            leftProp: left,
            rightProp: right
        )
    }

    public var presetMatch: AgentAvatarPreset? {
        AgentAvatarPreset.allCases.first { $0.recipe == self }
    }

    public static func random() -> OctopusAvatarRecipe {
        var rng = SystemRandomNumberGenerator()
        return random(using: &rng)
    }

    public static func random<G: RandomNumberGenerator>(using rng: inout G) -> OctopusAvatarRecipe {
        let nonNoneHats = OctopusHeadwear.allCases.filter { $0 != .none }
        let nonNoneLeft = OctopusLeftProp.allCases.filter { $0 != .none }
        let nonNoneRight = OctopusRightProp.allCases.filter { $0 != .none }
        return OctopusAvatarRecipe(
            bodyColor: OctopusBodyColor.allCases.randomElement(using: &rng) ?? .mint,
            expression: OctopusExpression.allCases.randomElement(using: &rng) ?? .happy,
            headwear: Bool.random(using: &rng)
                ? (nonNoneHats.randomElement(using: &rng) ?? .paperPlane)
                : (OctopusHeadwear.allCases.randomElement(using: &rng) ?? .none),
            eyewear: OctopusEyewear.allCases.randomElement(using: &rng) ?? .none,
            neckwear: OctopusNeckwear.allCases.randomElement(using: &rng) ?? .none,
            leftProp: Bool.random(using: &rng)
                ? (nonNoneLeft.randomElement(using: &rng) ?? .pen)
                : (OctopusLeftProp.allCases.randomElement(using: &rng) ?? .none),
            rightProp: Bool.random(using: &rng)
                ? (nonNoneRight.randomElement(using: &rng) ?? .stickyNote)
                : (OctopusRightProp.allCases.randomElement(using: &rng) ?? .none)
        )
    }
}

public enum AgentAvatarPreset: String, Sendable, Codable, Equatable, Hashable, CaseIterable, Identifiable {
    case tietiezhi
    case builder
    case planner
    case scout
    case keeper
    case courier
    case scholar
    case wizard
    case guardian
    case astronaut

    public var id: String { rawValue }

    public var resourceName: String { "avatar-\(rawValue)" }

    public var displayName: String {
        switch self {
        case .tietiezhi: return "贴贴纸章鱼"
        case .builder: return "工程章鱼"
        case .planner: return "规划章鱼"
        case .scout: return "侦察章鱼"
        case .keeper: return "管家章鱼"
        case .courier: return "信使章鱼"
        case .scholar: return "学者章鱼"
        case .wizard: return "灵感章鱼"
        case .guardian: return "守望章鱼"
        case .astronaut: return "星际章鱼"
        }
    }

    public var fallbackSymbol: String {
        switch self {
        case .tietiezhi: return "sparkles"
        case .builder: return "hammer"
        case .planner: return "list.bullet.clipboard"
        case .scout: return "safari"
        case .keeper: return "tray.full"
        case .courier: return "envelope"
        case .scholar: return "book"
        case .wizard: return "wand.and.stars"
        case .guardian: return "shield"
        case .astronaut: return "moon.stars"
        }
    }

    public var recipe: OctopusAvatarRecipe {
        switch self {
        case .tietiezhi:
            return OctopusAvatarRecipe(
                bodyColor: .mint, expression: .happy, headwear: .paperPlane,
                eyewear: .none, neckwear: .bowtie, leftProp: .pen, rightProp: .stickyNote
            )
        case .builder:
            return OctopusAvatarRecipe(
                bodyColor: .mint, expression: .happy, headwear: .hardHat,
                eyewear: .none, neckwear: .none, leftProp: .wrench, rightProp: .gear
            )
        case .planner:
            return OctopusAvatarRecipe(
                bodyColor: .sky, expression: .gentle, headwear: .none,
                eyewear: .roundGlasses, neckwear: .none, leftProp: .clock, rightProp: .clipboard
            )
        case .scout:
            return OctopusAvatarRecipe(
                bodyColor: .mint, expression: .curious, headwear: .safariHat,
                eyewear: .none, neckwear: .none, leftProp: .magnifier, rightProp: .compass
            )
        case .keeper:
            return OctopusAvatarRecipe(
                bodyColor: .peach, expression: .gentle, headwear: .none,
                eyewear: .none, neckwear: .bowtie, leftProp: .stickyNotes, rightProp: .folder
            )
        case .courier:
            return OctopusAvatarRecipe(
                bodyColor: .mint, expression: .happy, headwear: .mailCap,
                eyewear: .none, neckwear: .none, leftProp: .pen, rightProp: .envelope
            )
        case .scholar:
            return OctopusAvatarRecipe(
                bodyColor: .lavender, expression: .gentle, headwear: .gradCap,
                eyewear: .roundGlasses, neckwear: .none, leftProp: .none, rightProp: .book
            )
        case .wizard:
            return OctopusAvatarRecipe(
                bodyColor: .lavender, expression: .wink, headwear: .wizardHat,
                eyewear: .none, neckwear: .scarf, leftProp: .wand, rightProp: .star
            )
        case .guardian:
            return OctopusAvatarRecipe(
                bodyColor: .sky, expression: .focused, headwear: .headphones,
                eyewear: .none, neckwear: .none, leftProp: .shield, rightProp: .codeCard
            )
        case .astronaut:
            return OctopusAvatarRecipe(
                bodyColor: .mint, expression: .happy, headwear: .antenna,
                eyewear: .goggles, neckwear: .collar, leftProp: .star, rightProp: .none
            )
        }
    }
}
