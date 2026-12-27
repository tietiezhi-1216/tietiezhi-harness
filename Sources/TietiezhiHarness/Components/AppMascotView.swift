import AppKit
import SwiftUI

/// Renders the transparent Tietiezhi octopus mascot (no white square icon frame) from `Bundle.module`.
public struct AppMascotView: View {
    public var size: CGFloat = 48

    public init(size: CGFloat = 48) {
        self.size = size
    }

    private static let cachedImage: NSImage? = {
        if let url = Bundle.module.url(forResource: "octopus-mascot", withExtension: "png", subdirectory: "Brand"),
           let img = NSImage(contentsOf: url) {
            return img
        }
        if let icnsURL = Bundle.main.url(forResource: "AppIcon", withExtension: "icns"),
           let img = NSImage(contentsOf: icnsURL) {
            return img
        }
        return NSApplication.shared.applicationIconImage
    }()

    public var body: some View {
        if let img = Self.cachedImage {
            Image(nsImage: img)
                .resizable()
                .interpolation(.high)
                .aspectRatio(contentMode: .fit)
                .frame(width: size, height: size)
        } else {
            Image(systemName: "sparkles")
                .font(.system(size: size * 0.52, weight: .semibold))
                .foregroundStyle(HarnessTheme.mintAccent)
                .frame(width: size, height: size)
        }
    }
}
