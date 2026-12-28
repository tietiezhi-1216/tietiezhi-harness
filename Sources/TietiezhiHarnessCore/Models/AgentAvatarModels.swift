import Foundation

// MARK: - Modular Tietiezhi Octopus Avatar System (11 Dimensions + Custom Color Wheel)

public struct OctopusPaletteRGB: Sendable, Codable, Equatable, Hashable {
    public let r: Double
    public let g: Double
    public let b: Double

    public init(_ r: Double, _ g: Double, _ b: Double) {
        self.r = min(1.0, max(0.0, r))
        self.g = min(1.0, max(0.0, g))
        self.b = min(1.0, max(0.0, b))
    }

    public init?(hex: String) {
        guard let normalized = Self.normalizeHex(hex) else { return nil }
        let body = normalized.dropFirst()
        guard let value = UInt32(body, radix: 16) else { return nil }
        let r = Double((value >> 16) & 0xFF) / 255.0
        let g = Double((value >> 8) & 0xFF) / 255.0
        let b = Double(value & 0xFF) / 255.0
        self.init(r, g, b)
    }

    public var hexString: String {
        let ri = Int((r * 255.0).rounded())
        let gi = Int((g * 255.0).rounded())
        let bi = Int((b * 255.0).rounded())
        return String(format: "#%02X%02X%02X", max(0, min(255, ri)), max(0, min(255, gi)), max(0, min(255, bi)))
    }

    public static func normalizeHex(_ raw: String) -> String? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        let stripped = trimmed.hasPrefix("#") ? String(trimmed.dropFirst()) : trimmed
        guard stripped.count == 6,
              stripped.allSatisfy({ ("0"..."9").contains($0) || ("a"..."f").contains($0) || ("A"..."F").contains($0) }) else {
            return nil
        }
        return "#\(stripped.uppercased())"
    }

    public func toHSB() -> (h: Double, s: Double, b: Double) {
        let maxV = max(r, max(g, b))
        let minV = min(r, min(g, b))
        let delta = maxV - minV
        var h = 0.0
        if delta > 0.0001 {
            if maxV == r {
                h = ((g - b) / delta).truncatingRemainder(dividingBy: 6.0)
            } else if maxV == g {
                h = ((b - r) / delta) + 2.0
            } else {
                h = ((r - g) / delta) + 4.0
            }
            h /= 6.0
            if h < 0 { h += 1.0 }
        }
        let s = maxV > 0.0001 ? (delta / maxV) : 0.0
        return (h, s, maxV)
    }

    public static func fromHSB(h: Double, s: Double, b: Double) -> OctopusPaletteRGB {
        let hue = ((h.truncatingRemainder(dividingBy: 1.0)) + 1.0).truncatingRemainder(dividingBy: 1.0)
        let sat = min(1.0, max(0.0, s))
        let bri = min(1.0, max(0.0, b))
        let c = bri * sat
        let x = c * (1.0 - abs((hue * 6.0).truncatingRemainder(dividingBy: 2.0) - 1.0))
        let m = bri - c
        let (r1, g1, b1): (Double, Double, Double) = switch Int(hue * 6.0) {
        case 0: (c, x, 0)
        case 1: (x, c, 0)
        case 2: (0, c, x)
        case 3: (0, x, c)
        case 4: (x, 0, c)
        default: (c, 0, x)
        }
        return OctopusPaletteRGB(r1 + m, g1 + m, b1 + m)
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

    /// Automatically derives a harmonious kawaii 8-color palette from any arbitrary `#RRGGBB` color.
    public static func harmonized(fromHex hex: String) -> OctopusColorPalette {
        guard let base = OctopusPaletteRGB(hex: hex) else {
            return OctopusBodyColor.mint.palette
        }
        let (h, s, b) = base.toHSB()
        let isWarm = (h < 0.17 || h > 0.90) && s > 0.20
        let isPinkRed = (h < 0.07 || h > 0.86) && s > 0.22

        let top: OctopusPaletteRGB
        let bottom: OctopusPaletteRGB
        let shade: OctopusPaletteRGB
        let fold: OctopusPaletteRGB
        let outline: OctopusPaletteRGB

        if b < 0.36 {
            // Deep/midnight custom colors keep lifted specular highlight so details read cleanly in Dark Mode
            top = .fromHSB(h: h, s: max(0.15, s * 0.72), b: min(0.66, b + 0.28))
            bottom = .fromHSB(h: h, s: s, b: max(0.28, b + 0.10))
            shade = .fromHSB(h: h, s: min(1.0, s * 1.08), b: max(0.18, b - 0.02))
            fold = .fromHSB(h: h, s: s * 0.40, b: min(0.82, b + 0.42))
            outline = .fromHSB(h: h, s: min(0.80, s), b: 0.14)
        } else if s < 0.09 {
            // Neutral cream / silver / glacier custom tones
            top = .fromHSB(h: h, s: s * 0.6, b: min(0.99, b + 0.08))
            bottom = .fromHSB(h: h, s: min(0.14, s + 0.04), b: max(0.55, b - 0.10))
            shade = .fromHSB(h: h, s: min(0.18, s + 0.06), b: max(0.42, b - 0.22))
            fold = .fromHSB(h: h, s: s * 0.3, b: min(1.0, b + 0.14))
            outline = OctopusPaletteRGB(0.23, 0.28, 0.33)
        } else {
            top = .fromHSB(h: h, s: s * 0.68, b: min(0.99, max(0.58, b + 0.16)))
            bottom = .fromHSB(h: h, s: min(1.0, s * 0.96), b: min(0.90, max(0.38, b - 0.05)))
            shade = .fromHSB(h: h, s: min(1.0, s * 1.12), b: max(0.25, b - 0.17))
            fold = .fromHSB(h: h, s: s * 0.30, b: min(1.0, max(0.80, b + 0.26)))
            outline = .fromHSB(h: h, s: min(0.82, max(0.24, s * 0.92)), b: 0.27)
        }

        let cheek = isPinkRed ? OctopusPaletteRGB(0.99, 0.67, 0.47) : OctopusPaletteRGB(0.96, 0.54, 0.50)
        let accent = isWarm ? OctopusPaletteRGB(0.26, 0.74, 0.72) : OctopusPaletteRGB(0.96, 0.61, 0.27)
        let accentDark = isWarm ? OctopusPaletteRGB(0.15, 0.52, 0.52) : OctopusPaletteRGB(0.79, 0.40, 0.14)

        return OctopusColorPalette(
            top: top, bottom: bottom, shade: shade, foldHighlight: fold,
            outline: outline, cheek: cheek, accent: accent, accentDark: accentDark
        )
    }
}

public enum OctopusBodyColor: String, Sendable, Codable, Equatable, Hashable, CaseIterable, Identifiable {
    case mint
    case sky
    case lavender
    case peach
    case sakura
    case lemon
    case matcha
    case coral
    case glacier
    case cream
    case midnight
    case caramel

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .mint: return "薄荷青"
        case .sky: return "天空蓝"
        case .lavender: return "芋泥紫"
        case .peach: return "暖杏橙"
        case .sakura: return "樱花粉"
        case .lemon: return "奶油黄"
        case .matcha: return "抹茶绿"
        case .coral: return "珊瑚红"
        case .glacier: return "冰川灰"
        case .cream: return "奶油白"
        case .midnight: return "墨夜蓝"
        case .caramel: return "焦糖棕"
        }
    }

    public var palette: OctopusColorPalette {
        switch self {
        case .mint:
            return OctopusColorPalette(
                top: .init(0.69, 0.94, 0.90), bottom: .init(0.45, 0.80, 0.77),
                shade: .init(0.35, 0.70, 0.68), foldHighlight: .init(0.86, 0.98, 0.96),
                outline: .init(0.11, 0.34, 0.38), cheek: .init(0.96, 0.56, 0.49),
                accent: .init(0.96, 0.61, 0.27), accentDark: .init(0.79, 0.40, 0.14)
            )
        case .sky:
            return OctopusColorPalette(
                top: .init(0.68, 0.89, 0.99), bottom: .init(0.44, 0.74, 0.93),
                shade: .init(0.34, 0.62, 0.84), foldHighlight: .init(0.87, 0.96, 1.00),
                outline: .init(0.11, 0.30, 0.44), cheek: .init(0.97, 0.57, 0.56),
                accent: .init(0.96, 0.63, 0.26), accentDark: .init(0.78, 0.42, 0.14)
            )
        case .lavender:
            return OctopusColorPalette(
                top: .init(0.84, 0.79, 0.99), bottom: .init(0.66, 0.58, 0.92),
                shade: .init(0.55, 0.47, 0.82), foldHighlight: .init(0.94, 0.91, 1.00),
                outline: .init(0.24, 0.18, 0.44), cheek: .init(0.97, 0.57, 0.65),
                accent: .init(0.97, 0.64, 0.27), accentDark: .init(0.79, 0.43, 0.15)
            )
        case .peach:
            return OctopusColorPalette(
                top: .init(1.00, 0.85, 0.69), bottom: .init(0.96, 0.67, 0.44),
                shade: .init(0.87, 0.55, 0.32), foldHighlight: .init(1.00, 0.94, 0.86),
                outline: .init(0.43, 0.24, 0.12), cheek: .init(0.95, 0.47, 0.42),
                accent: .init(0.26, 0.72, 0.70), accentDark: .init(0.16, 0.52, 0.52)
            )
        case .sakura:
            return OctopusColorPalette(
                top: .init(1.00, 0.80, 0.87), bottom: .init(0.95, 0.58, 0.71),
                shade: .init(0.85, 0.46, 0.60), foldHighlight: .init(1.00, 0.92, 0.95),
                outline: .init(0.44, 0.16, 0.27), cheek: .init(0.96, 0.43, 0.52),
                accent: .init(0.97, 0.67, 0.28), accentDark: .init(0.78, 0.45, 0.15)
            )
        case .lemon:
            return OctopusColorPalette(
                top: .init(1.00, 0.95, 0.68), bottom: .init(0.95, 0.82, 0.40),
                shade: .init(0.85, 0.70, 0.28), foldHighlight: .init(1.00, 0.98, 0.86),
                outline: .init(0.40, 0.30, 0.09), cheek: .init(0.96, 0.55, 0.44),
                accent: .init(0.25, 0.71, 0.69), accentDark: .init(0.15, 0.52, 0.51)
            )
        case .matcha:
            return OctopusColorPalette(
                top: .init(0.78, 0.93, 0.72), bottom: .init(0.54, 0.79, 0.49),
                shade: .init(0.43, 0.68, 0.39), foldHighlight: .init(0.91, 0.98, 0.88),
                outline: .init(0.18, 0.35, 0.18), cheek: .init(0.96, 0.57, 0.50),
                accent: .init(0.96, 0.63, 0.27), accentDark: .init(0.78, 0.42, 0.15)
            )
        case .coral:
            return OctopusColorPalette(
                top: .init(1.00, 0.71, 0.66), bottom: .init(0.95, 0.48, 0.44),
                shade: .init(0.83, 0.36, 0.33), foldHighlight: .init(1.00, 0.89, 0.86),
                outline: .init(0.45, 0.14, 0.15), cheek: .init(1.00, 0.73, 0.52),
                accent: .init(0.32, 0.80, 0.77), accentDark: .init(0.17, 0.56, 0.55)
            )
        case .glacier:
            return OctopusColorPalette(
                top: .init(0.85, 0.90, 0.95), bottom: .init(0.66, 0.74, 0.82),
                shade: .init(0.54, 0.63, 0.73), foldHighlight: .init(0.95, 0.97, 0.99),
                outline: .init(0.21, 0.28, 0.36), cheek: .init(0.95, 0.58, 0.58),
                accent: .init(0.96, 0.62, 0.28), accentDark: .init(0.78, 0.41, 0.14)
            )
        case .cream:
            return OctopusColorPalette(
                top: .init(0.99, 0.96, 0.90), bottom: .init(0.92, 0.86, 0.76),
                shade: .init(0.83, 0.76, 0.65), foldHighlight: .init(1.00, 0.99, 0.96),
                outline: .init(0.34, 0.28, 0.22), cheek: .init(0.96, 0.58, 0.54),
                accent: .init(0.95, 0.56, 0.28), accentDark: .init(0.75, 0.38, 0.14)
            )
        case .midnight:
            return OctopusColorPalette(
                top: .init(0.38, 0.48, 0.72), bottom: .init(0.24, 0.32, 0.54),
                shade: .init(0.17, 0.23, 0.42), foldHighlight: .init(0.60, 0.69, 0.88),
                outline: .init(0.10, 0.14, 0.26), cheek: .init(0.96, 0.55, 0.62),
                accent: .init(1.00, 0.76, 0.32), accentDark: .init(0.82, 0.52, 0.14)
            )
        case .caramel:
            return OctopusColorPalette(
                top: .init(0.87, 0.70, 0.54), bottom: .init(0.72, 0.51, 0.35),
                shade: .init(0.60, 0.40, 0.26), foldHighlight: .init(0.95, 0.86, 0.76),
                outline: .init(0.33, 0.19, 0.10), cheek: .init(0.96, 0.54, 0.47),
                accent: .init(0.32, 0.76, 0.73), accentDark: .init(0.18, 0.54, 0.53)
            )
        }
    }
}

public enum OctopusBodyTone: Sendable, Codable, Equatable, Hashable {
    case preset(OctopusBodyColor)
    case custom(hex: String)

    public var token: String {
        switch self {
        case .preset(let color): return color.rawValue
        case .custom(let hex): return OctopusPaletteRGB.normalizeHex(hex) ?? OctopusBodyColor.mint.rawValue
        }
    }

    public var displayName: String {
        switch self {
        case .preset(let color): return color.displayName
        case .custom(let hex): return OctopusPaletteRGB.normalizeHex(hex) ?? hex
        }
    }

    public var palette: OctopusColorPalette {
        switch self {
        case .preset(let color): return color.palette
        case .custom(let hex): return OctopusColorPalette.harmonized(fromHex: hex)
        }
    }

    public var swatchRGB: OctopusPaletteRGB {
        switch self {
        case .preset(let color): return color.palette.top
        case .custom(let hex): return OctopusPaletteRGB(hex: hex) ?? OctopusBodyColor.mint.palette.top
        }
    }

    public init?(token: String) {
        let trimmed = token.trimmingCharacters(in: .whitespacesAndNewlines)
        if let preset = OctopusBodyColor(rawValue: trimmed) {
            self = .preset(preset)
            return
        }
        if let hex = OctopusPaletteRGB.normalizeHex(trimmed) {
            self = .custom(hex: hex)
            return
        }
        return nil
    }
}

public enum OctopusPattern: String, Sendable, Codable, Equatable, Hashable, CaseIterable, Identifiable {
    case solid
    case polkaDots = "polka_dots"
    case stripes
    case starSpots = "star_spots"
    case freckles
    case ruledLines = "ruled_lines"
    case dualTone = "dual_tone"

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .solid: return "纯色"
        case .polkaDots: return "波点"
        case .stripes: return "糖果条纹"
        case .starSpots: return "星斑"
        case .freckles: return "小雀斑"
        case .ruledLines: return "便签横线"
        case .dualTone: return "双色渐变"
        }
    }
}

public enum OctopusExpression: String, Sendable, Codable, Equatable, Hashable, CaseIterable, Identifiable {
    case happy
    case gentle
    case focused
    case wink
    case curious
    case starry
    case shy
    case sleepy
    case smug
    case laugh

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .happy: return "元气笑"
        case .gentle: return "温柔笑"
        case .focused: return "专注"
        case .wink: return "眨眼"
        case .curious: return "好奇"
        case .starry: return "星星眼"
        case .shy: return "害羞"
        case .sleepy: return "打瞌睡"
        case .smug: return "得意"
        case .laugh: return "大笑"
        }
    }
}

public enum OctopusCheekStyle: String, Sendable, Codable, Equatable, Hashable, CaseIterable, Identifiable {
    case classic
    case animeBlush = "anime_blush"
    case bandaid
    case hearts
    case stars
    case bolts
    case none

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .classic: return "经典腮红"
        case .animeBlush: return "斜线害羞"
        case .bandaid: return "创可贴"
        case .hearts: return "小爱心"
        case .stars: return "小星星"
        case .bolts: return "小闪电"
        case .none: return "无"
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
    case beret
    case chefHat = "chef_hat"
    case hairBow = "hair_bow"
    case sprout
    case pirateHat = "pirate_hat"
    case beanie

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
        case .beret: return "贝雷帽"
        case .chefHat: return "厨师帽"
        case .hairBow: return "蝴蝶结"
        case .sprout: return "小嫩芽"
        case .pirateHat: return "海盗帽"
        case .beanie: return "毛线帽"
        }
    }
}

public enum OctopusEyewear: String, Sendable, Codable, Equatable, Hashable, CaseIterable, Identifiable {
    case none
    case roundGlasses = "round_glasses"
    case sunglasses
    case goggles
    case monocle
    case catEye = "cat_eye"
    case pixelShades = "pixel_shades"
    case heartGlasses = "heart_glasses"

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .none: return "无"
        case .roundGlasses: return "圆框眼镜"
        case .sunglasses: return "酷墨镜"
        case .goggles: return "护目镜"
        case .monocle: return "单片镜"
        case .catEye: return "猫眼眼镜"
        case .pixelShades: return "像素墨镜"
        case .heartGlasses: return "心形眼镜"
        }
    }
}

public enum OctopusNeckwear: String, Sendable, Codable, Equatable, Hashable, CaseIterable, Identifiable {
    case none
    case bowtie
    case tie
    case collar
    case scarf
    case necklace
    case cape
    case bellCollar = "bell_collar"

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .none: return "无"
        case .bowtie: return "暖橙领结"
        case .tie: return "小领带"
        case .collar: return "宇航项圈"
        case .scarf: return "小围巾"
        case .necklace: return "珍珠项链"
        case .cape: return "小斗篷"
        case .bellCollar: return "铃铛项圈"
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
    case gamepad
    case flower
    case lightning
    case mic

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
        case .gamepad: return "游戏手柄"
        case .flower: return "小花"
        case .lightning: return "闪电"
        case .mic: return "麦克风"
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
    case camera
    case boba
    case trophy
    case heart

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
        case .camera: return "相机"
        case .boba: return "奶茶"
        case .trophy: return "奖杯"
        case .heart: return "爱心"
        }
    }
}

public enum OctopusAura: String, Sendable, Codable, Equatable, Hashable, CaseIterable, Identifiable {
    case none
    case sparkles
    case floatingHearts = "floating_hearts"
    case musicNotes = "music_notes"
    case ideaBulb = "idea_bulb"
    case zzz
    case waterBubbles = "water_bubbles"

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .none: return "无"
        case .sparkles: return "闪光星芒"
        case .floatingHearts: return "漂浮爱心"
        case .musicNotes: return "漂浮音符"
        case .ideaBulb: return "灵感灯泡"
        case .zzz: return "睡眠 Zzz"
        case .waterBubbles: return "小水泡"
        }
    }
}

public enum OctopusBackdrop: String, Sendable, Codable, Equatable, Hashable, CaseIterable, Identifiable {
    case none
    case softCircle = "soft_circle"
    case squircleBadge = "squircle_badge"
    case haloRing = "halo_ring"
    case bubbles
    case starfield
    case gridPaper = "grid_paper"
    case sunsetDisc = "sunset_disc"

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .none: return "透明无底"
        case .softCircle: return "柔光圆"
        case .squircleBadge: return "圆角徽章"
        case .haloRing: return "彩虹光环"
        case .bubbles: return "气泡海"
        case .starfield: return "星空点点"
        case .gridPaper: return "方格便签"
        case .sunsetDisc: return "暖阳渐变"
        }
    }
}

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
