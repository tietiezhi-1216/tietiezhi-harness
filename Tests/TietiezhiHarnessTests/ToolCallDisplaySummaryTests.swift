import Foundation
import Testing
import TietiezhiHarnessCore

@Suite("Tool Call Display Summary Tests")
struct ToolCallDisplaySummaryTests {
    @Test("file_read extracts filename, line range badge, and directory mode")
    func testFileReadSummary() {
        let lineRead = ToolCallDisplayFormatter.summarize(
            name: "file_read",
            argumentsJSON: #"{"path":"Sources/TietiezhiHarness/Views/ChatView.swift","start_line":10,"end_line":80}"#
        )
        #expect(lineRead.symbolName == "doc.text")
        #expect(lineRead.activeVerb == "正在读取")
        #expect(lineRead.completedVerb == "已读取")
        #expect(lineRead.failedVerb == "读取失败")
        #expect(lineRead.target == "ChatView.swift")
        #expect(lineRead.detailBadge == "L10-80")
        #expect(lineRead.isMonospaceTarget == true)
        #expect(lineRead.category == .read)

        let dirRead = ToolCallDisplayFormatter.summarize(
            name: "file_read",
            argumentsJSON: #"{"path":".","max_depth":2}"#
        )
        #expect(dirRead.symbolName == "folder")
        #expect(dirRead.activeVerb == "正在浏览目录")
        #expect(dirRead.completedVerb == "已浏览目录")
        #expect(dirRead.target == "工作区")
        #expect(dirRead.detailBadge == "目录")
    }

    @Test("file_edit, file_write, file_search, and shell_run summarize cleanly")
    func testWorkspaceToolSummaries() {
        let batchEdit = ToolCallDisplayFormatter.summarize(
            name: "file_edit",
            argumentsJSON: #"{"path":"Sources/AgentModeSelector.swift","edits":[{"old_text":"a","new_text":"b"},{"old_text":"c","new_text":"d"},{"old_text":"e","new_text":"f"}]}"#
        )
        #expect(batchEdit.symbolName == "pencil.line")
        #expect(batchEdit.activeVerb == "正在编辑")
        #expect(batchEdit.target == "AgentModeSelector.swift")
        #expect(batchEdit.detailBadge == "3 处修改")
        #expect(batchEdit.category == .edit)

        let writeCall = ToolCallDisplayFormatter.summarize(
            name: "file_write",
            argumentsJSON: #"{"path":"README.md","content":"hello"}"#
        )
        #expect(writeCall.completedVerb == "已写入")
        #expect(writeCall.target == "README.md")

        let searchCall = ToolCallDisplayFormatter.summarize(
            name: "file_search",
            argumentsJSON: #"{"query":"ShimmerLabel","path":"Sources/TietiezhiHarness"}"#
        )
        #expect(searchCall.symbolName == "magnifyingglass")
        #expect(searchCall.target == "“ShimmerLabel”")
        #expect(searchCall.detailBadge == "TietiezhiHarness")
        #expect(searchCall.isMonospaceTarget == false)

        let shellCall = ToolCallDisplayFormatter.summarize(
            name: "shell_run",
            argumentsJSON: #"{"command":"swift test\n  --filter   ToolCallDisplaySummaryTests"}"#
        )
        #expect(shellCall.symbolName == "terminal")
        #expect(shellCall.activeVerb == "正在运行")
        #expect(shellCall.target == "swift test --filter ToolCallDisplaySummaryTests")
        #expect(shellCall.category == .command)
    }

    @Test("web, macOS native, MCP, and partial streaming JSON degrade gracefully")
    func testExtendedAndPartialJSONSummaries() {
        let webFetch = ToolCallDisplayFormatter.summarize(
            name: "web_fetch",
            argumentsJSON: #"{"url":"https://developer.apple.com/documentation/appkit/nsmenuitem"}"#
        )
        #expect(webFetch.symbolName == "link")
        #expect(webFetch.target == "developer.apple.com/documentation/appkit/nsmenu…")
        #expect(webFetch.category == .web)

        let calCreate = ToolCallDisplayFormatter.summarize(
            name: "calendar_create",
            argumentsJSON: #"{"title":"产品评审会","start_iso":"2026-12-29T10:00:00Z"}"#
        )
        #expect(calCreate.activeVerb == "正在创建日程")
        #expect(calCreate.target == "产品评审会")
        #expect(calCreate.category == .macos)

        let notesSearch = ToolCallDisplayFormatter.summarize(
            name: "notes_search",
            argumentsJSON: #"{"query":"发布清单"}"#
        )
        #expect(notesSearch.completedVerb == "已搜索备忘录")
        #expect(notesSearch.target == "“发布清单”")

        let mcpCall = ToolCallDisplayFormatter.summarize(
            name: "mcp__github_list_prs",
            argumentsJSON: #"{"repo":"tietiezhi"}"#
        )
        #expect(mcpCall.target == "github_list_prs")
        #expect(mcpCall.detailBadge == "tietiezhi")
        #expect(mcpCall.category == .other)

        // Incomplete JSON mid-stream still extracts path cleanly
        let partial = ToolCallDisplayFormatter.summarize(
            name: "file_read",
            argumentsJSON: #"{"path":"Sources/ChatTurnComponents.swift","start_li"#
        )
        #expect(partial.target == "ChatTurnComponents.swift")
    }

    @Test("summarizeTurn aggregates categories, extractReasoningHeadline strips markdown, formatDuration formats ms/s")
    func testTurnSummaryHeadlineAndDuration() {
        let calls: [ToolCallRecord] = [
            ToolCallRecord(id: "1", name: "file_read", argumentsJSON: #"{"path":"A.swift"}"#),
            ToolCallRecord(id: "2", name: "file_read", argumentsJSON: #"{"path":"B.swift"}"#),
            ToolCallRecord(id: "3", name: "file_edit", argumentsJSON: #"{"path":"A.swift"}"#),
            ToolCallRecord(id: "4", name: "shell_run", argumentsJSON: #"{"command":"swift test"}"#),
        ]
        #expect(
            ToolCallDisplayFormatter.summarizeTurn(toolCalls: calls, hasReasoning: true)
                == "已读取 2 个文件 · 修改 1 个文件 · 运行 1 条命令"
        )
        #expect(
            ToolCallDisplayFormatter.summarizeTurn(toolCalls: [], hasReasoning: true)
                == "已思考"
        )

        let reasoning = """
        First let's check the existing structure.
        **分析对话流渲染与扫光边界**
        Then we can apply the mask cleanly.
        """
        #expect(ToolCallDisplayFormatter.extractReasoningHeadline(reasoning) == "分析对话流渲染与扫光边界")
        #expect(ToolCallDisplayFormatter.extractReasoningHeadline("   \n  ") == nil)

        #expect(ToolCallDisplayFormatter.formatDuration(ms: 42) == "42ms")
        #expect(ToolCallDisplayFormatter.formatDuration(ms: 1460) == "1.5s")

        #expect(ToolCallDisplayFormatter.mergeTurnReasoning(["  ", "\n"]) == nil)
        let single = ToolCallDisplayFormatter.mergeTurnReasoning(["  先读取配置文件  "])
        #expect(single?.text == "先读取配置文件")
        #expect(single?.segmentCount == 1)

        let multi = ToolCallDisplayFormatter.mergeTurnReasoning(["定位问题", "", "验证修复"])
        #expect(multi?.segmentCount == 2)
        #expect(multi?.text == "第 1 步思考\n定位问题\n\n第 2 步思考\n验证修复")
    }

    @Test("ActiveToolCallReconciler deduplicates persisted tool calls and overlays live execution state")
    func activeToolCallDeduplicationAndLiveOverlay() {
        let convID = UUID()
        let callA = ToolCallRecord(id: "call_a", name: "web_fetch", argumentsJSON: #"{"url":"https://a.test"}"#)
        let callB = ToolCallRecord(id: "call_b", name: "web_fetch", argumentsJSON: #"{"url":"https://b.test"}"#)
        let callC = ToolCallRecord(id: "call_c", name: "shell_run", argumentsJSON: #"{"command":"pwd"}"#)

        let persistedAssistant = ChatMessage(
            conversationID: convID,
            role: .assistant,
            content: "",
            toolCalls: [callA, callB]
        )

        // Active calls include persisted callA/callB plus an unpersisted callC -> only callC remains for StreamingTurnView
        let liveA = ToolCallRecord(
            id: "call_a",
            name: "web_fetch",
            argumentsJSON: callA.argumentsJSON,
            output: "<html>ok</html>",
            isError: false,
            durationMs: 1700
        )
        let liveBRunning = ToolCallRecord(
            id: "call_b",
            name: "web_fetch",
            argumentsJSON: callB.argumentsJSON,
            output: nil
        )
        let unpersisted = ActiveToolCallReconciler.unpersistedActiveCalls(
            [liveA, liveBRunning, callC],
            persistedMessages: [persistedAssistant]
        )
        #expect(unpersisted.map(\.id) == ["call_c"])

        let liveMap = ActiveToolCallReconciler.liveCallsByID([liveA, liveBRunning])

        // 1. Completed live call overlays durationMs and output onto persisted call, isRunning == false
        let resolvedA = ActiveToolCallReconciler.resolvePersistedCall(
            callA,
            liveCallsByID: liveMap,
            persistedOutputsByCallID: [:],
            isTurnCompleted: false
        )
        #expect(resolvedA.isRunning == false)
        #expect(resolvedA.call.durationMs == 1700)
        #expect(resolvedA.mergedOutput == "<html>ok</html>")

        // 2. Currently running live call has isRunning == true
        let resolvedB = ActiveToolCallReconciler.resolvePersistedCall(
            callB,
            liveCallsByID: liveMap,
            persistedOutputsByCallID: [:],
            isTurnCompleted: false
        )
        #expect(resolvedB.isRunning == true)

        // 3. Queued call in an active turn (not started yet, no persisted output) has isRunning == true
        let resolvedQueued = ActiveToolCallReconciler.resolvePersistedCall(
            callB,
            liveCallsByID: [:],
            persistedOutputsByCallID: [:],
            isTurnCompleted: false
        )
        #expect(resolvedQueued.isRunning == true)

        // 4. After turn finishes, persisted call renders completed with persisted output and isRunning == false
        let resolvedDone = ActiveToolCallReconciler.resolvePersistedCall(
            callA,
            liveCallsByID: [:],
            persistedOutputsByCallID: ["call_a": "persisted body"],
            isTurnCompleted: true
        )
        #expect(resolvedDone.isRunning == false)
        #expect(resolvedDone.mergedOutput == "persisted body")
    }
}
