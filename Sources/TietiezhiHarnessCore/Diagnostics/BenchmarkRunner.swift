import Darwin
import Foundation

@_silgen_name("proc_listchildpids")
private func darwin_proc_listchildpids(_ ppid: pid_t, _ buffer: UnsafeMutableRawPointer?, _ buffersize: Int32) -> Int32

@_silgen_name("proc_name")
private func darwin_proc_name(_ pid: Int32, _ buffer: UnsafeMutableRawPointer?, _ buffersize: UInt32) -> Int32

@_silgen_name("proc_pidpath")
private func darwin_proc_pidpath(_ pid: Int32, _ buffer: UnsafeMutableRawPointer?, _ buffersize: UInt32) -> Int32

public struct BenchmarkReport: Sendable, Codable, Equatable {
    public var coldOpenAndSeedMs: Double
    public var concurrentSessions: Int
    public var totalConcurrentOperations: Int
    public var concurrentWriteMs: Double
    public var concurrentReadWriteOpsPerSec: Double
    public var compactionLatencyMs: Double
    public var compactedMessagesCount: Int
    public var residentMemoryBytes: UInt64
    public var residentMemoryMB: Double
    public var hasNodeOrElectronChildProcess: Bool
    public var timestamp: Date

    public init(
        coldOpenAndSeedMs: Double,
        concurrentSessions: Int,
        totalConcurrentOperations: Int,
        concurrentWriteMs: Double,
        concurrentReadWriteOpsPerSec: Double,
        compactionLatencyMs: Double,
        compactedMessagesCount: Int,
        residentMemoryBytes: UInt64,
        hasNodeOrElectronChildProcess: Bool,
        timestamp: Date = Date()
    ) {
        self.coldOpenAndSeedMs = coldOpenAndSeedMs
        self.concurrentSessions = concurrentSessions
        self.totalConcurrentOperations = totalConcurrentOperations
        self.concurrentWriteMs = concurrentWriteMs
        self.concurrentReadWriteOpsPerSec = concurrentReadWriteOpsPerSec
        self.compactionLatencyMs = compactionLatencyMs
        self.compactedMessagesCount = compactedMessagesCount
        self.residentMemoryBytes = residentMemoryBytes
        self.residentMemoryMB = Double(residentMemoryBytes) / (1024.0 * 1024.0)
        self.hasNodeOrElectronChildProcess = hasNodeOrElectronChildProcess
        self.timestamp = timestamp
    }
}

public enum BenchmarkRunner {
    public static func currentResidentMemoryBytes() -> UInt64 {
        var info = mach_task_basic_info()
        var count = mach_msg_type_number_t(MemoryLayout<mach_task_basic_info>.size / MemoryLayout<natural_t>.size)
        let kr: kern_return_t = withUnsafeMutablePointer(to: &info) { ptr in
            ptr.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { intPtr in
                task_info(mach_task_self_, task_flavor_t(MACH_TASK_BASIC_INFO), intPtr, &count)
            }
        }
        guard kr == KERN_SUCCESS else { return 0 }
        return UInt64(info.resident_size)
    }

    public static func runAll(
        concurrentSessions: Int = 8,
        messagesPerSession: Int = 20,
        compactionMessageCount: Int = 60
    ) async throws -> BenchmarkReport {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("tietiezhi-bench-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let dbURL = tempDir.appendingPathComponent("benchmark.sqlite")

        // 1. Cold open + WAL + seed latency
        let openStart = DispatchTime.now().uptimeNanoseconds
        let store = try await HarnessStore.open(url: dbURL)
        let openEnd = DispatchTime.now().uptimeNanoseconds
        let coldOpenAndSeedMs = Double(openEnd - openStart) / 1_000_000.0

        // 2. Multi-session concurrent SQLite WAL read/write throughput
        let safeSessions = max(2, concurrentSessions)
        let safeMessages = max(4, messagesPerSession)
        var conversationIDs: [UUID] = []
        for idx in 0..<safeSessions {
            let conv = try await store.createConversation(
                title: "Bench Session \(idx)",
                workspacePath: tempDir.path
            )
            conversationIDs.append(conv.id)
        }

        let rwStart = DispatchTime.now().uptimeNanoseconds
        try await withThrowingTaskGroup(of: Int.self) { group in
            for convID in conversationIDs {
                group.addTask {
                    var ops = 0
                    for step in 0..<safeMessages {
                        let role: MessageRole = (step % 2 == 0) ? .user : .assistant
                        let usage: TokenUsage? = (role == .assistant)
                            ? TokenUsage(inputTokens: 120, outputTokens: 45, estimatedCostUSD: 0.0005)
                            : nil
                        _ = try await store.appendMessage(ChatMessage(
                            conversationID: convID,
                            role: role,
                            content: "Concurrent WAL payload step \(step) for session \(convID.uuidString)",
                            usage: usage
                        ))
                        ops += 1
                        _ = try await store.listMessages(conversationID: convID, includeCompacted: false)
                        ops += 1
                    }
                    return ops
                }
            }
            for try await _ in group {}
        }
        let rwEnd = DispatchTime.now().uptimeNanoseconds
        let rwElapsedNs = max(1, rwEnd - rwStart)
        let concurrentWriteMs = Double(rwElapsedNs) / 1_000_000.0
        let totalOps = safeSessions * safeMessages * 2
        let opsPerSec = Double(totalOps) / (Double(rwElapsedNs) / 1_000_000_000.0)

        // 3. Compaction latency on a long conversation (deterministic offline compaction)
        let compConv = try await store.createConversation(
            title: "Compaction Bench",
            workspacePath: tempDir.path
        )
        let largeChunk = String(repeating: "Swift concurrency SQLite WAL context block. ", count: 24)
        for i in 0..<max(12, compactionMessageCount) {
            _ = try await store.appendMessage(ChatMessage(
                conversationID: compConv.id,
                role: (i % 2 == 0) ? .user : .assistant,
                content: "Turn \(i): \(largeChunk)"
            ))
        }
        let loadedConv = try await store.loadConversation(id: compConv.id) ?? compConv
        let allMsgs = try await store.listMessages(conversationID: compConv.id, includeCompacted: false)
        let tightModel = ModelDescriptor(
            id: "bench-compact-model",
            displayName: "Bench Compact Model",
            vendor: .ollama,
            wireProtocol: .openAIChatCompletions,
            contextWindow: 4_000,
            maxOutputTokens: 2_048,
            supportsThinking: false,
            supportedThinkingLevels: [.off]
        )
        let compactor = ConversationCompactor()
        let compStart = DispatchTime.now().uptimeNanoseconds
        let compResult = try await compactor.compactIfNeeded(
            conversation: loadedConv,
            messages: allMsgs,
            agent: AgentProfile.builtInPresets[0],
            model: tightModel,
            store: store,
            llmClient: nil,
            resolvedCredential: nil,
            providerConfig: nil,
            keepRecentCount: 6
        )
        let compEnd = DispatchTime.now().uptimeNanoseconds
        let compactionLatencyMs = Double(compEnd - compStart) / 1_000_000.0

        // 4. Process memory footprint & live child process scan
        let residentBytes = currentResidentMemoryBytes()
        let hasNodeOrElectron = detectNodeOrElectronChildProcess()

        return BenchmarkReport(
            coldOpenAndSeedMs: coldOpenAndSeedMs,
            concurrentSessions: safeSessions,
            totalConcurrentOperations: totalOps,
            concurrentWriteMs: concurrentWriteMs,
            concurrentReadWriteOpsPerSec: opsPerSec,
            compactionLatencyMs: compactionLatencyMs,
            compactedMessagesCount: compResult.compactedCount,
            residentMemoryBytes: residentBytes,
            hasNodeOrElectronChildProcess: hasNodeOrElectron
        )
    }

    public static func detectNodeOrElectronChildProcess() -> Bool {
        let selfPID = getpid()
        let byteEstimate = darwin_proc_listchildpids(selfPID, nil, 0)
        let capacity = max(64, Int(byteEstimate) / MemoryLayout<pid_t>.stride + 16)
        var pids = [pid_t](repeating: 0, count: capacity)
        let bufferSize = Int32(pids.count * MemoryLayout<pid_t>.stride)
        let returnedBytes = pids.withUnsafeMutableBytes { rawBuf in
            darwin_proc_listchildpids(selfPID, rawBuf.baseAddress, bufferSize)
        }
        guard returnedBytes > 0 else { return false }
        let count = Int(returnedBytes) / MemoryLayout<pid_t>.stride

        for idx in 0..<min(count, pids.count) {
            let pid = pids[idx]
            guard pid > 0 else { continue }

            var nameBuf = [UInt8](repeating: 0, count: 256)
            _ = darwin_proc_name(pid, &nameBuf, UInt32(nameBuf.count))
            let name = String(decoding: nameBuf.prefix(while: { $0 != 0 }), as: UTF8.self).lowercased()

            var pathBuf = [UInt8](repeating: 0, count: 4096)
            _ = darwin_proc_pidpath(pid, &pathBuf, UInt32(pathBuf.count))
            let path = String(decoding: pathBuf.prefix(while: { $0 != 0 }), as: UTF8.self).lowercased()
            let execName = URL(fileURLWithPath: path).lastPathComponent

            if name == "node" || name == "electron" || name.contains("electron helper")
                || execName == "node" || execName == "electron" {
                return true
            }
        }
        return false
    }
}
