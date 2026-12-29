import Foundation

/// Resolved render state for a persisted tool call overlaid with any live in-flight execution record.
public struct ResolvedToolCallDisplay: Equatable, Sendable {
    public let call: ToolCallRecord
    public let mergedOutput: String?
    public let isRunning: Bool

    public init(call: ToolCallRecord, mergedOutput: String?, isRunning: Bool) {
        self.call = call
        self.mergedOutput = mergedOutput
        self.isRunning = isRunning
    }
}

/// Reconciles live in-flight tool execution records (`activeToolCalls`) with persisted
/// assistant `ChatMessage.toolCalls` so each tool call renders exactly once in the timeline,
/// seamlessly transitioning from queued/running shimmer to completed state with duration.
public enum ActiveToolCallReconciler {
    public static func persistedCallIDs(in messages: [ChatMessage]) -> Set<String> {
        var ids = Set<String>()
        for message in messages {
            for call in message.toolCalls {
                ids.insert(call.id)
            }
        }
        return ids
    }

    /// Returns only active tool calls that are NOT already present in persisted timeline messages.
    /// Prevents `StreamingTurnView` from duplicating tool rows already rendered inside `AgentTurnView`.
    public static func unpersistedActiveCalls(
        _ activeCalls: [ToolCallRecord],
        persistedMessages: [ChatMessage]
    ) -> [ToolCallRecord] {
        guard !activeCalls.isEmpty else { return [] }
        let persistedIDs = persistedCallIDs(in: persistedMessages)
        return activeCalls.filter { !persistedIDs.contains($0.id) }
    }

    public static func liveCallsByID(_ activeCalls: [ToolCallRecord]) -> [String: ToolCallRecord] {
        Dictionary(
            activeCalls.map { ($0.id, $0) },
            uniquingKeysWith: { _, latest in latest }
        )
    }

    public static func resolvePersistedCall(
        _ persisted: ToolCallRecord,
        liveCallsByID: [String: ToolCallRecord],
        persistedOutputsByCallID: [String: String],
        isTurnCompleted: Bool
    ) -> ResolvedToolCallDisplay {
        let live = liveCallsByID[persisted.id]
        let effectiveCall = live ?? persisted
        let mergedOutput = live?.output ?? persistedOutputsByCallID[persisted.id]
        let isRunning: Bool
        if let live {
            isRunning = live.output == nil
        } else {
            isRunning = !isTurnCompleted && persistedOutputsByCallID[persisted.id] == nil
        }
        return ResolvedToolCallDisplay(
            call: effectiveCall,
            mergedOutput: mergedOutput,
            isRunning: isRunning
        )
    }
}
