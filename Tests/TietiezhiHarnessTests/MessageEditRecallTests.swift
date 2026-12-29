import Foundation
import Testing
@testable import TietiezhiHarnessCore

@Suite("User Message Edit & Recall Store Truncation")
struct MessageEditRecallTests {
    @Test("truncateMessages removes target and subsequent messages and recalculates usage")
    func truncatesFromMiddleUserMessage() async throws {
        let store = try await HarnessStore.open(url: nil)
        let conv = try await store.createConversation(
            title: "编辑撤回测试",
            workspacePath: "/tmp/edit-recall-ws",
            vendor: .openai,
            modelID: "gpt-5.4",
            thinkingLevel: .medium
        )

        let u1 = try await store.appendMessage(ChatMessage(
            conversationID: conv.id, role: .user, content: "第一条提问"
        ))
        let a1 = try await store.appendMessage(ChatMessage(
            conversationID: conv.id, role: .assistant, content: "第一条回复",
            usage: TokenUsage(inputTokens: 100, outputTokens: 50, reasoningTokens: 10, cachedInputTokens: 20, estimatedCostUSD: 0.01)
        ))
        let u2 = try await store.appendMessage(ChatMessage(
            conversationID: conv.id, role: .user, content: "第二条待撤回提问"
        ))
        _ = try await store.appendMessage(ChatMessage(
            conversationID: conv.id, role: .assistant, content: "第二条回复",
            usage: TokenUsage(inputTokens: 300, outputTokens: 120, reasoningTokens: 30, cachedInputTokens: 0, estimatedCostUSD: 0.04)
        ))

        let result = try await store.truncateMessages(conversationID: conv.id, fromMessageID: u2.id)
        #expect(result.removedMessage.id == u2.id)
        #expect(result.removedMessage.content == "第二条待撤回提问")
        #expect(result.remainingMessages.map(\.id) == [u1.id, a1.id])
        #expect(result.conversation.totalUsage.inputTokens == 100)
        #expect(result.conversation.totalUsage.outputTokens == 50)
        #expect(result.conversation.totalUsage.reasoningTokens == 10)
        #expect(result.conversation.totalUsage.cachedInputTokens == 20)

        let persisted = try await store.listMessages(conversationID: conv.id, includeCompacted: true)
        #expect(persisted.map(\.id) == [u1.id, a1.id])
        let loadedConv = try await store.loadConversation(id: conv.id)
        #expect(loadedConv?.totalUsage.inputTokens == 100)
        #expect(loadedConv?.totalUsage.outputTokens == 50)
    }

    @Test("truncateMessages from first message empties conversation and resets compaction")
    func truncatesFromFirstMessageResetsCompactionAndUsage() async throws {
        let store = try await HarnessStore.open(url: nil)
        let conv = try await store.createConversation(
            title: "首条撤回",
            workspacePath: "/tmp/edit-recall-ws",
            vendor: .openai,
            modelID: "gpt-5.4",
            thinkingLevel: .medium
        )

        let u1 = try await store.appendMessage(ChatMessage(
            conversationID: conv.id, role: .user, content: "首条消息"
        ))
        let a1 = try await store.appendMessage(ChatMessage(
            conversationID: conv.id, role: .assistant, content: "首条回复",
            usage: TokenUsage(inputTokens: 200, outputTokens: 80)
        ))
        try await store.applyCompaction(
            conversationID: conv.id,
            compactedMessageIDs: [u1.id, a1.id],
            summary: "早期摘要"
        )

        let result = try await store.truncateMessages(conversationID: conv.id, fromMessageID: u1.id)
        #expect(result.remainingMessages.isEmpty)
        #expect(result.conversation.totalUsage == .zero)
        #expect(result.conversation.compactedSummary == nil)
        #expect(result.conversation.compactedMessageCount == 0)
    }

    @Test("truncateMessages throws for unknown conversation or message")
    func throwsForMissingEntities() async throws {
        let store = try await HarnessStore.open(url: nil)
        let missingConvID = UUID()
        let missingMsgID = UUID()

        do {
            _ = try await store.truncateMessages(conversationID: missingConvID, fromMessageID: missingMsgID)
            Issue.record("Expected conversationNotFound error")
        } catch HarnessStoreError.conversationNotFound(let id) {
            #expect(id == missingConvID)
        }

        let conv = try await store.createConversation(
            title: "缺失消息",
            workspacePath: "/tmp/edit-recall-ws",
            vendor: .openai,
            modelID: "gpt-5.4",
            thinkingLevel: .medium
        )
        do {
            _ = try await store.truncateMessages(conversationID: conv.id, fromMessageID: missingMsgID)
            Issue.record("Expected messageNotFound error")
        } catch HarnessStoreError.messageNotFound(let id) {
            #expect(id == missingMsgID)
        }
    }
}
