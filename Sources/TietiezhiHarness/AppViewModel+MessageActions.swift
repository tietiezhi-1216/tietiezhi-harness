import Foundation
import TietiezhiHarnessCore

extension AppViewModel {
    /// Recalls a user message (removing it and all subsequent turns from SQLite and memory)
    /// and puts its original text back into the bottom composer for quick tweaking.
    public func recallUserMessage(messageID: UUID) async {
        guard let store,
              let activeConv = activeConversation,
              conversations.contains(where: { $0.id == activeConv.id }) else {
            return
        }
        let convID = activeConv.id
        if runningConversationIDs.contains(convID) {
            await stopRun(conversationID: convID)
        }
        do {
            let result = try await store.truncateMessages(
                conversationID: convID,
                fromMessageID: messageID
            )
            applyTruncatedConversation(result, store: store)
            draftByConversation[convID] = result.removedMessage.content
            statusNotice = "已撤回消息并放回输入框"
        } catch {
            errorMessageByConversation[convID] = "撤回消息失败：\(error.localizedDescription)"
        }
    }

    /// Edits a previous user message in place by rolling back the conversation to that turn
    /// and immediately re-sending the updated prompt to regenerate the reply.
    public func editAndResendUserMessage(messageID: UUID, newContent: String) async {
        let trimmed = newContent.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty,
              let store,
              let activeConv = activeConversation,
              conversations.contains(where: { $0.id == activeConv.id }) else {
            return
        }
        let convID = activeConv.id
        if runningConversationIDs.contains(convID) {
            await stopRun(conversationID: convID)
        }
        do {
            let result = try await store.truncateMessages(
                conversationID: convID,
                fromMessageID: messageID
            )
            applyTruncatedConversation(result, store: store)
            await sendMessage(trimmed, conversationID: convID)
        } catch {
            errorMessageByConversation[convID] = "编辑消息失败：\(error.localizedDescription)"
        }
    }

    private func applyTruncatedConversation(
        _ result: TruncatedConversationResult,
        store: HarnessStore
    ) {
        let convID = result.conversation.id
        if let idx = conversations.firstIndex(where: { $0.id == convID }) {
            conversations[idx] = result.conversation
        }
        messagesByConversation[convID] = result.remainingMessages
        touchMessageCache(for: convID)
        errorMessageByConversation.removeValue(forKey: convID)
        compactionBannerByConversation.removeValue(forKey: convID)
        if lastSentUserMessageID == result.removedMessage.id {
            lastSentUserMessageID = nil
        }
        Task { [weak self] in
            guard let self else { return }
            if let summary = try? await store.totalUsageSummary() {
                self.totalUsageSummary = summary
            }
        }
    }
}
