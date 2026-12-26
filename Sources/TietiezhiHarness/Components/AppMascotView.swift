import AppKit
import SwiftUI

/// Renders the signature Tietiezhi white-background octopus icon natively from AppIcon.icns.
public struct AppMascotView: View {
    public var size: CGFloat = 48

    public init(size: CGFloat = 48) {
        self.size = size
    }

    private static let cachedImage: NSImage? = {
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
            RoundedRectangle(cornerRadius: size * 0.24, style: .continuous)
                .fill(HarnessTheme.mintAccent.opacity(0.18))
                .frame(width: size, height: size)
                .overlay(
                    Image(systemName: "sparkles")
                        .font(.system(size: size * 0.42, weight: .semibold))
                        .foregroundStyle(HarnessTheme.mintAccent)
                )
        }
    }
}
