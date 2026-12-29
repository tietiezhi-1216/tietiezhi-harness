import Foundation
import SwiftUI
import TietiezhiHarnessCore

/// Bounded, memory-pressure-aware `NSCache` for settled Markdown block ASTs and inline `AttributedString`s.
/// Streaming chunks bypass this cache so rapidly mutating partial strings never churn or evict settled history.
@MainActor
final class MarkdownRenderCache {
    static let shared = MarkdownRenderCache()

    private static let maxBlockBytes = 65_536
    private static let maxInlineBytes = 8_192

    private final class BlocksBox: NSObject {
        let blocks: [MarkdownBlock]
        init(_ blocks: [MarkdownBlock]) { self.blocks = blocks }
    }

    private final class InlineBox: NSObject {
        let attributed: AttributedString
        init(_ attributed: AttributedString) { self.attributed = attributed }
    }

    private let blocksCache: NSCache<NSString, BlocksBox> = {
        let c = NSCache<NSString, BlocksBox>()
        c.countLimit = 256
        c.totalCostLimit = 6 * 1024 * 1024
        return c
    }()

    private let inlineCache: NSCache<NSString, InlineBox> = {
        let c = NSCache<NSString, InlineBox>()
        c.countLimit = 512
        c.totalCostLimit = 4 * 1024 * 1024
        return c
    }()

    private init() {}

    func blocks(for markdown: String) -> [MarkdownBlock] {
        let byteCount = markdown.utf8.count
        guard byteCount <= Self.maxBlockBytes else {
            return MarkdownBlockParser.parse(markdown)
        }
        let key = "\(byteCount)|\(markdown)" as NSString
        if let cached = blocksCache.object(forKey: key) {
            return cached.blocks
        }
        let parsed = MarkdownBlockParser.parse(markdown)
        blocksCache.setObject(BlocksBox(parsed), forKey: key, cost: max(1, byteCount * 2))
        return parsed
    }

    func inlineAttributedString(
        for raw: String,
        colorScheme: ColorScheme,
        isSecondary: Bool,
        build: () -> AttributedString
    ) -> AttributedString {
        let byteCount = raw.utf8.count
        guard byteCount <= Self.maxInlineBytes else {
            return build()
        }
        let key = "\(colorScheme == .dark ? 1 : 0)|\(isSecondary ? 1 : 0)|\(byteCount)|\(raw)" as NSString
        if let cached = inlineCache.object(forKey: key) {
            return cached.attributed
        }
        let built = build()
        inlineCache.setObject(InlineBox(built), forKey: key, cost: max(1, byteCount * 4))
        return built
    }
}
