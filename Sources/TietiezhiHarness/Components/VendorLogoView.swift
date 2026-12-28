import AppKit
import SwiftUI
import TietiezhiHarnessCore

/// Official AI vendor brand mark loader backed by bundled MIT-licensed `lobehub/lobe-icons` PNG assets.
/// Automatically adapts monochrome marks (OpenAI, Grok, Groq, OpenRouter, Ollama) to Dark/Light macOS appearances.
public struct VendorLogoView: View {
    public let vendor: VendorID
    public var size: CGFloat = 18

    @Environment(\.colorScheme) private var colorScheme

    public init(vendor: VendorID, size: CGFloat = 18, showBadgeBackground: Bool = false) {
        self.vendor = vendor
        self.size = size
    }

    public var body: some View {
        Group {
            if let image = Self.logoImage(for: vendor, isDark: colorScheme == .dark) {
                Image(nsImage: image)
                    .resizable()
                    .interpolation(.high)
                    .aspectRatio(contentMode: .fit)
            } else {
                Image(systemName: "slider.horizontal.3")
                    .font(.system(size: size * 0.72, weight: .medium))
                    .foregroundStyle(.secondary)
            }
        }
        .frame(width: size, height: size)
        .accessibilityLabel(vendor.displayName)
    }

    @MainActor
    private static var imageCache: [String: NSImage] = [:]

    @MainActor
    static func logoImage(for vendor: VendorID, isDark: Bool) -> NSImage? {
        guard let resourceName = assetName(for: vendor, isDark: isDark) else {
            return nil
        }
        if let cached = imageCache[resourceName] {
            return cached
        }
        guard let url = Bundle.module.url(
            forResource: resourceName,
            withExtension: "png",
            subdirectory: "VendorLogos"
        ), let img = NSImage(contentsOf: url) else {
            return nil
        }
        imageCache[resourceName] = img
        return img
    }

    @MainActor
    static func menuIcon(for vendor: VendorID, isDark: Bool, pointSize: CGFloat = 16) -> NSImage? {
        guard let source = logoImage(for: vendor, isDark: isDark) else { return nil }
        let targetSize = NSSize(width: pointSize, height: pointSize)
        let image = NSImage(size: targetSize, flipped: false) { dstRect in
            NSGraphicsContext.current?.imageInterpolation = .high
            source.draw(
                in: dstRect,
                from: NSRect(origin: .zero, size: source.size),
                operation: .sourceOver,
                fraction: 1.0
            )
            return true
        }
        image.isTemplate = false
        return image
    }

    private static func assetName(for vendor: VendorID, isDark: Bool) -> String? {
        let suffix = isDark ? "dark" : "light"
        switch vendor {
        case .openai: return "openai_\(suffix)"
        case .anthropic: return "claude-color"
        case .googleGemini: return "gemini-color"
        case .deepseek: return "deepseek-color"
        case .qwen: return "qwen-color"
        case .zhipu: return "zhipu-color"
        case .moonshot: return "kimi-color"
        case .xai: return "grok_\(suffix)"
        case .groq: return "groq_\(suffix)"
        case .openrouter: return "openrouter_\(suffix)"
        case .magpie: return "magpie_\(suffix)"
        case .mistral: return "mistral-color"
        case .ollama: return "ollama_\(suffix)"
        case .customOpenAICompatible: return nil
        }
    }
}
