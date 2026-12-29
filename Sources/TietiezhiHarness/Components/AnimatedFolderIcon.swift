import SwiftUI

/// Material Icons folder icon with smooth spring transition between closed `folder` and open `folder_open`.
public struct AnimatedFolderIcon: View {
    public var isOpen: Bool
    public var size: CGFloat = 15

    public init(isOpen: Bool, size: CGFloat = 15) {
        self.isOpen = isOpen
        self.size = size
    }

    public var body: some View {
        MaterialFolderIcon(isOpen: isOpen, size: size, useSemanticColor: false)
            .scaleEffect(isOpen ? 1.03 : 1.0)
            .animation(.spring(response: 0.22, dampingFraction: 0.78), value: isOpen)
    }
}
