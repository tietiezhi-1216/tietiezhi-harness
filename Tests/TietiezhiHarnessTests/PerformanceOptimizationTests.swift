import Foundation
import Testing
@testable import TietiezhiHarnessCore

@Suite("Performance & Memory Policy Tests")
struct PerformanceOptimizationTests {
    @Test("ConversationLRUCachePolicy evicts oldest idle conversations while strictly protecting active and running threads")
    func testConversationLRUCachePolicyEvictionAndProtection() {
        var policy = ConversationLRUCachePolicy(maxCachedConversations: 3)
        let ids = (0..<6).map { _ in UUID() }

        for id in ids {
            policy.touch(id)
        }
        // Re-touch ids[0] so it becomes most recently used
        policy.touch(ids[0])

        let cached = Set(ids)
        // Protect ids[1] (e.g. background streaming) and ids[0] (active)
        let protected: Set<UUID> = [ids[0], ids[1]]

        let evicted = policy.evictionCandidates(cachedIDs: cached, protectedIDs: protected)
        // Order from oldest to newest before eviction: [ids[1], ids[2], ids[3], ids[4], ids[5], ids[0]]
        // ids[1] is protected -> must evict ids[2], ids[3], ids[4] to bring count 6 -> 3
        #expect(evicted == [ids[2], ids[3], ids[4]])
        #expect(!evicted.contains(ids[0]))
        #expect(!evicted.contains(ids[1]))

        // Removing an entry cleans accessOrder cleanly
        policy.remove(ids[5])
        #expect(!policy.accessOrder.contains(ids[5]))
    }

    @Test("ConversationLRUCachePolicy does not evict when all cached threads are actively running")
    func testConversationLRUCachePolicyRespectsAllProtected() {
        var policy = ConversationLRUCachePolicy(maxCachedConversations: 2)
        let ids = (0..<4).map { _ in UUID() }
        for id in ids { policy.touch(id) }

        let evicted = policy.evictionCandidates(cachedIDs: Set(ids), protectedIDs: Set(ids))
        #expect(evicted.isEmpty)
    }

    @Test("ChatMessageWindow.slice returns full array within limit and never splits assistant tool-call turns")
    func testChatMessageWindowSliceAndToolBoundaryAlignment() {
        let convID = UUID()
        let msgs: [ChatMessage] = [
            ChatMessage(conversationID: convID, sequence: 1, role: .user, content: "Q1"),
            ChatMessage(
                conversationID: convID,
                sequence: 2,
                role: .assistant,
                content: "",
                toolCalls: [ToolCallRecord(id: "c1", name: "read_file", argumentsJSON: "{}")]
            ),
            ChatMessage(conversationID: convID, sequence: 3, role: .tool, content: "file content", toolCallID: "c1", toolName: "read_file"),
            ChatMessage(conversationID: convID, sequence: 4, role: .assistant, content: "Done"),
            ChatMessage(conversationID: convID, sequence: 5, role: .user, content: "Q2"),
        ]

        // Within limit -> no hidden messages
        let full = ChatMessageWindow.slice(msgs, limit: 10)
        #expect(full.hiddenCount == 0)
        #expect(full.visible.count == 5)

        // Limit = 3 would normally start at index 2 (.tool) -> must step back to index 1 (.assistant tool_call)
        let sliced = ChatMessageWindow.slice(msgs, limit: 3)
        #expect(sliced.hiddenCount == 1)
        #expect(sliced.visible.count == 4)
        #expect(sliced.visible.first?.role == .assistant)
        #expect(sliced.visible.first?.sequence == 2)
    }
}
