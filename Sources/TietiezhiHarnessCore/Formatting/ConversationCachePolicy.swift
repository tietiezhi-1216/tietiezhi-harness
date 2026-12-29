import Foundation

/// Bounded LRU eviction policy for in-memory conversation message caches.
/// Keeps the active conversation, actively running/streaming conversations, and unsent drafts
/// strictly protected while capping idle cached conversations to prevent unbounded RSS growth.
public struct ConversationLRUCachePolicy: Sendable, Equatable {
    public let maxCachedConversations: Int
    public private(set) var accessOrder: [UUID] = []

    public init(maxCachedConversations: Int = 10) {
        self.maxCachedConversations = max(1, maxCachedConversations)
    }

    public mutating func touch(_ id: UUID) {
        if let idx = accessOrder.firstIndex(of: id) {
            accessOrder.remove(at: idx)
        }
        accessOrder.append(id)
    }

    public mutating func remove(_ id: UUID) {
        accessOrder.removeAll { $0 == id }
    }

    /// Returns oldest unprotected conversation IDs that should be evicted from memory so the
    /// remaining cached count stays within `maxCachedConversations`.
    public mutating func evictionCandidates(
        cachedIDs: Set<UUID>,
        protectedIDs: Set<UUID>
    ) -> [UUID] {
        // Drop stale entries that are no longer cached
        accessOrder.removeAll { !cachedIDs.contains($0) }

        guard cachedIDs.count > maxCachedConversations else { return [] }
        let excess = cachedIDs.count - maxCachedConversations
        var evicted: [UUID] = []
        evicted.reserveCapacity(excess)

        // First evict any cached IDs not tracked in accessOrder
        let tracked = Set(accessOrder)
        for id in cachedIDs where !tracked.contains(id) && !protectedIDs.contains(id) {
            evicted.append(id)
            if evicted.count >= excess { break }
        }

        // Then evict oldest tracked IDs from the front of accessOrder
        if evicted.count < excess {
            for id in accessOrder where !protectedIDs.contains(id) {
                evicted.append(id)
                if evicted.count >= excess { break }
            }
        }

        if !evicted.isEmpty {
            let evictedSet = Set(evicted)
            accessOrder.removeAll { evictedSet.contains($0) }
        }
        return evicted
    }
}

/// Pure windowing helper for long conversations so the message timeline renders the newest
/// slice without splitting an assistant tool-call message from its following `.tool` outputs.
public enum ChatMessageWindow {
    public static func slice(
        _ messages: [ChatMessage],
        limit: Int
    ) -> (visible: [ChatMessage], hiddenCount: Int) {
        let clampedLimit = max(1, limit)
        guard messages.count > clampedLimit else {
            return (messages, 0)
        }

        var startIndex = messages.count - clampedLimit
        // Never start the visible window in the middle of `.tool` outputs; step back to include
        // the preceding `.assistant` message that issued those tool calls.
        while startIndex > 0 && messages[startIndex].role == .tool {
            startIndex -= 1
        }
        if startIndex > 0 && messages[startIndex].role == .assistant && !messages[startIndex].toolCalls.isEmpty {
            // Already cleanly aligned on the assistant tool-call turn.
        }

        return (Array(messages[startIndex...]), startIndex)
    }
}
