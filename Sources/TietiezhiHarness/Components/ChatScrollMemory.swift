import CoreGraphics
import Foundation

struct ConversationScrollSnapshot: Equatable {
    var isPinnedToBottom: Bool
    var offsetY: CGFloat
    var isFarFromBottom: Bool

    init(isPinnedToBottom: Bool, offsetY: CGFloat, isFarFromBottom: Bool = false) {
        self.isPinnedToBottom = isPinnedToBottom
        self.offsetY = offsetY
        self.isFarFromBottom = isFarFromBottom
    }
}

/// Session-scoped per-conversation scroll memory.
/// Intentionally avoids `@Published` so high-frequency scroll updates trigger zero SwiftUI re-renders.
@MainActor
final class ChatScrollMemory {
    static let shared = ChatScrollMemory()

    private var snapshots: [UUID: ConversationScrollSnapshot] = [:]

    private init() {}

    func snapshot(for conversationID: UUID) -> ConversationScrollSnapshot? {
        snapshots[conversationID]
    }

    func isPinnedToBottom(for conversationID: UUID) -> Bool {
        snapshots[conversationID]?.isPinnedToBottom ?? true
    }

    func save(_ snapshot: ConversationScrollSnapshot, for conversationID: UUID) {
        snapshots[conversationID] = snapshot
    }

    func pinToBottom(for conversationID: UUID) {
        snapshots[conversationID] = ConversationScrollSnapshot(
            isPinnedToBottom: true,
            offsetY: 0,
            isFarFromBottom: false
        )
    }
}
