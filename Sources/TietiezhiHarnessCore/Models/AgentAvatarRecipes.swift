import Foundation

public struct OctopusAvatarRecipe: Sendable, Codable, Equatable, Hashable {
    public static let v1Prefix = "octo:v1:"
    public static let encodingPrefix = "octo:v2:"

    public var bodyTone: OctopusBodyTone
    public var pattern: OctopusPattern
    public var expression: OctopusExpression
    public var cheekStyle: OctopusCheekStyle
    public var headwear: OctopusHeadwear
    public var eyewear: OctopusEyewear
    public var neckwear: OctopusNeckwear
    public var leftProp: OctopusLeftProp
    public var rightProp: OctopusRightProp
    public var aura: OctopusAura
    public var backdrop: OctopusBackdrop

    public init(
        bodyTone: OctopusBodyTone = .preset(.mint),
        pattern: OctopusPattern = .solid,
        expression: OctopusExpression = .happy,
        cheekStyle: OctopusCheekStyle = .classic,
        headwear: OctopusHeadwear = .none,
        eyewear: OctopusEyewear = .none,
        neckwear: OctopusNeckwear = .none,
        leftProp: OctopusLeftProp = .none,
        rightProp: OctopusRightProp = .none,
        aura: OctopusAura = .none,
        backdrop: OctopusBackdrop = .none
    ) {
        self.bodyTone = bodyTone
        self.pattern = pattern
        self.expression = expression
        self.cheekStyle = cheekStyle
        self.headwear = headwear
        self.eyewear = eyewear
        self.neckwear = neckwear
        self.leftProp = leftProp
        self.rightProp = rightProp
        self.aura = aura
        self.backdrop = backdrop
    }

    public init(
        bodyColor: OctopusBodyColor,
        pattern: OctopusPattern = .solid,
        expression: OctopusExpression = .happy,
        cheekStyle: OctopusCheekStyle = .classic,
        headwear: OctopusHeadwear = .none,
        eyewear: OctopusEyewear = .none,
        neckwear: OctopusNeckwear = .none,
        leftProp: OctopusLeftProp = .none,
        rightProp: OctopusRightProp = .none,
        aura: OctopusAura = .none,
        backdrop: OctopusBackdrop = .none
    ) {
        self.init(
            bodyTone: .preset(bodyColor),
            pattern: pattern,
            expression: expression,
            cheekStyle: cheekStyle,
            headwear: headwear,
            eyewear: eyewear,
            neckwear: neckwear,
            leftProp: leftProp,
            rightProp: rightProp,
            aura: aura,
            backdrop: backdrop
        )
    }

    public var encodedID: String {
        "\(Self.encodingPrefix)\(bodyTone.token):\(pattern.rawValue):\(expression.rawValue):\(cheekStyle.rawValue):\(headwear.rawValue):\(eyewear.rawValue):\(neckwear.rawValue):\(leftProp.rawValue):\(rightProp.rawValue):\(aura.rawValue):\(backdrop.rawValue)"
    }

    public init?(encodedID: String) {
        let trimmed = encodedID.trimmingCharacters(in: .whitespacesAndNewlines)
        if let preset = AgentAvatarPreset(rawValue: trimmed) {
            self = preset.recipe
            return
        }
        if trimmed.hasPrefix(Self.encodingPrefix) {
            let payload = String(trimmed.dropFirst(Self.encodingPrefix.count))
            let parts = payload.split(separator: ":", omittingEmptySubsequences: false).map(String.init)
            guard parts.count == 11,
                  let tone = OctopusBodyTone(token: parts[0]),
                  let pattern = OctopusPattern(rawValue: parts[1]),
                  let expr = OctopusExpression(rawValue: parts[2]),
                  let cheek = OctopusCheekStyle(rawValue: parts[3]),
                  let hat = OctopusHeadwear(rawValue: parts[4]),
                  let eye = OctopusEyewear(rawValue: parts[5]),
                  let neck = OctopusNeckwear(rawValue: parts[6]),
                  let left = OctopusLeftProp(rawValue: parts[7]),
                  let right = OctopusRightProp(rawValue: parts[8]),
                  let aura = OctopusAura(rawValue: parts[9]),
                  let backdrop = OctopusBackdrop(rawValue: parts[10]) else {
                return nil
            }
            self.init(
                bodyTone: tone, pattern: pattern, expression: expr, cheekStyle: cheek,
                headwear: hat, eyewear: eye, neckwear: neck, leftProp: left, rightProp: right,
                aura: aura, backdrop: backdrop
            )
            return
        }
        if trimmed.hasPrefix(Self.v1Prefix) {
            let payload = String(trimmed.dropFirst(Self.v1Prefix.count))
            let parts = payload.split(separator: ":", omittingEmptySubsequences: false).map(String.init)
            guard parts.count == 7,
                  let tone = OctopusBodyTone(token: parts[0]),
                  let expr = OctopusExpression(rawValue: parts[1]),
                  let hat = OctopusHeadwear(rawValue: parts[2]),
                  let eye = OctopusEyewear(rawValue: parts[3]),
                  let neck = OctopusNeckwear(rawValue: parts[4]),
                  let left = OctopusLeftProp(rawValue: parts[5]),
                  let right = OctopusRightProp(rawValue: parts[6]) else {
                return nil
            }
            self.init(
                bodyTone: tone, pattern: .solid, expression: expr, cheekStyle: .classic,
                headwear: hat, eyewear: eye, neckwear: neck, leftProp: left, rightProp: right,
                aura: .none, backdrop: .none
            )
            return
        }
        return nil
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
        let nonNoneAuras = OctopusAura.allCases.filter { $0 != .none }
        let nonNoneBackdrops = OctopusBackdrop.allCases.filter { $0 != .none }
        let patterns = OctopusPattern.allCases
        let cheeks = OctopusCheekStyle.allCases.filter { $0 != .none }

        return OctopusAvatarRecipe(
            bodyTone: .preset(OctopusBodyColor.allCases.randomElement(using: &rng) ?? .mint),
            pattern: Int.random(in: 0..<10, using: &rng) < 4
                ? (patterns.randomElement(using: &rng) ?? .solid)
                : .solid,
            expression: OctopusExpression.allCases.randomElement(using: &rng) ?? .happy,
            cheekStyle: Int.random(in: 0..<10, using: &rng) < 5
                ? .classic
                : (cheeks.randomElement(using: &rng) ?? .classic),
            headwear: Int.random(in: 0..<10, using: &rng) < 8
                ? (nonNoneHats.randomElement(using: &rng) ?? .paperPlane)
                : .none,
            eyewear: Int.random(in: 0..<10, using: &rng) < 5
                ? (OctopusEyewear.allCases.randomElement(using: &rng) ?? .none)
                : .none,
            neckwear: Int.random(in: 0..<10, using: &rng) < 6
                ? (OctopusNeckwear.allCases.randomElement(using: &rng) ?? .none)
                : .none,
            leftProp: Int.random(in: 0..<10, using: &rng) < 7
                ? (nonNoneLeft.randomElement(using: &rng) ?? .pen)
                : .none,
            rightProp: Int.random(in: 0..<10, using: &rng) < 7
                ? (nonNoneRight.randomElement(using: &rng) ?? .stickyNote)
                : .none,
            aura: Int.random(in: 0..<10, using: &rng) < 4
                ? (nonNoneAuras.randomElement(using: &rng) ?? .sparkles)
                : .none,
            backdrop: Int.random(in: 0..<10, using: &rng) < 3
                ? (nonNoneBackdrops.randomElement(using: &rng) ?? .softCircle)
                : .none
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
                bodyColor: .mint, pattern: .solid, expression: .happy, cheekStyle: .classic,
                headwear: .paperPlane, eyewear: .none, neckwear: .bowtie,
                leftProp: .pen, rightProp: .stickyNote, aura: .none, backdrop: .none
            )
        case .builder:
            return OctopusAvatarRecipe(
                bodyColor: .mint, pattern: .solid, expression: .happy, cheekStyle: .classic,
                headwear: .hardHat, eyewear: .none, neckwear: .none,
                leftProp: .wrench, rightProp: .gear, aura: .none, backdrop: .none
            )
        case .planner:
            return OctopusAvatarRecipe(
                bodyColor: .sky, pattern: .ruledLines, expression: .gentle, cheekStyle: .classic,
                headwear: .none, eyewear: .roundGlasses, neckwear: .none,
                leftProp: .clock, rightProp: .clipboard, aura: .none, backdrop: .none
            )
        case .scout:
            return OctopusAvatarRecipe(
                bodyColor: .matcha, pattern: .solid, expression: .curious, cheekStyle: .classic,
                headwear: .safariHat, eyewear: .none, neckwear: .none,
                leftProp: .magnifier, rightProp: .compass, aura: .none, backdrop: .none
            )
        case .keeper:
            return OctopusAvatarRecipe(
                bodyColor: .peach, pattern: .polkaDots, expression: .gentle, cheekStyle: .classic,
                headwear: .none, eyewear: .none, neckwear: .bowtie,
                leftProp: .stickyNotes, rightProp: .folder, aura: .none, backdrop: .none
            )
        case .courier:
            return OctopusAvatarRecipe(
                bodyColor: .mint, pattern: .solid, expression: .happy, cheekStyle: .classic,
                headwear: .mailCap, eyewear: .none, neckwear: .none,
                leftProp: .pen, rightProp: .envelope, aura: .sparkles, backdrop: .none
            )
        case .scholar:
            return OctopusAvatarRecipe(
                bodyColor: .lavender, pattern: .solid, expression: .gentle, cheekStyle: .classic,
                headwear: .gradCap, eyewear: .roundGlasses, neckwear: .none,
                leftProp: .none, rightProp: .book, aura: .none, backdrop: .none
            )
        case .wizard:
            return OctopusAvatarRecipe(
                bodyColor: .midnight, pattern: .starSpots, expression: .wink, cheekStyle: .stars,
                headwear: .wizardHat, eyewear: .none, neckwear: .cape,
                leftProp: .wand, rightProp: .star, aura: .sparkles, backdrop: .none
            )
        case .guardian:
            return OctopusAvatarRecipe(
                bodyColor: .sky, pattern: .solid, expression: .focused, cheekStyle: .bandaid,
                headwear: .headphones, eyewear: .none, neckwear: .none,
                leftProp: .shield, rightProp: .codeCard, aura: .none, backdrop: .none
            )
        case .astronaut:
            return OctopusAvatarRecipe(
                bodyColor: .glacier, pattern: .dualTone, expression: .starry, cheekStyle: .classic,
                headwear: .antenna, eyewear: .goggles, neckwear: .collar,
                leftProp: .star, rightProp: .none, aura: .sparkles, backdrop: .none
            )
        }
    }
}
