import Foundation
import Testing
@testable import TietiezhiHarnessCore

@Suite("Performance & Benchmark Tests")
struct PerformanceBenchmarkTests {
    @Test("BenchmarkRunner verifies native cold open, WAL throughput, compaction latency, low RSS, and zero Node/Electron")
    func testBenchmarkRunnerPerformanceAndNativeFootprint() async throws {
        let residentBefore = BenchmarkRunner.currentResidentMemoryBytes()
        #expect(residentBefore > 0)

        let report = try await BenchmarkRunner.runAll(
            concurrentSessions: 8,
            messagesPerSession: 20,
            compactionMessageCount: 60
        )

        #expect(report.coldOpenAndSeedMs >= 0)
        #expect(report.coldOpenAndSeedMs < 2_000)

        #expect(report.concurrentSessions == 8)
        #expect(report.totalConcurrentOperations == 320)
        #expect(report.concurrentWriteMs > 0)
        #expect(report.concurrentReadWriteOpsPerSec > 50)

        #expect(report.compactedMessagesCount > 0)
        #expect(report.compactionLatencyMs >= 0)
        #expect(report.compactionLatencyMs < 2_000)

        #expect(report.residentMemoryBytes > 0)
        #expect(report.residentMemoryMB > 0)
        #expect(report.residentMemoryMB < 512.0)

        #expect(report.hasNodeOrElectronChildProcess == false)
    }
}
