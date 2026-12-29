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

/// Bounded session-scoped per-conversation scroll memory (max 64 recent conversations).
/// Intentionally avoids `@Published` so high-frequency scroll updates trigger zero SwiftUI re-renders.
@MainActor
final class ChatScrollMemory {
    static let shared = ChatScrollMemory()
    private static let maxEntries = 64

    private var snapshots: [UUID: ConversationScrollSnapshot] = [:]
    private var accessOrder: [UUID] = []

    private init() {}

    func snapshot(for conversationID: UUID) -> ConversationScrollSnapshot? {
        snapshots[conversationID]
    }

    func isPinnedToBottom(for conversationID: UUID) -> Bool {
        snapshots[conversationID]?.isPinnedToBottom ?? true
    }

    func save(_ snapshot: ConversationScrollSnapshot, for conversationID: UUID) {
        snapshots[conversationID] = snapshot
        touch(conversationID)
    }

    func pinToBottom(for conversationID: UUID) {
        snapshots[conversationID] = ConversationScrollSnapshot(
            isPinnedToBottom: true,
            offsetY: 0,
            isFarFromBottom: false
        )
        touch(conversationID)
    }

    func remove(for conversationID: UUID) {
        snapshots.removeValue(forKey: conversationID)
        accessOrder.removeAll { $0 == conversationID }
    }

    private func touch(_ id: UUID) {
        if let idx = accessOrder.firstIndex(of: id) {
            accessOrder.remove(at: idx)
        }
        accessOrder.append(id)
        while accessOrder.count > Self.maxEntries {
            let oldest = accessOrder.removeFirst()
            snapshots.removeValue(forKey: oldest)
        }
    }
}
