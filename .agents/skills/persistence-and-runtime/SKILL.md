---
name: persistence-and-runtime
description: SQLite WAL 事务规范、HarnessStore 原子操作、AgentRunner 多会话并发与取消语义、自动压缩与标题生成以及 BenchmarkRunner。
---

# 持久化、多会话并发运行时与自动压缩规范

## 1. SQLite WAL 引擎（`SQLiteDatabase.swift`）

- **初始化 Pragmas**：文件数据库开启 `PRAGMA journal_mode = WAL;`、`PRAGMA synchronous = NORMAL;`、`PRAGMA foreign_keys = ON;`、`PRAGMA busy_timeout = 5000;`（内存库使用 `MEMORY` journal）。
- **Schema 迁移**：通过 `PRAGMA user_version` 管理（`v0 -> v1 -> v2`），核心表包括：`conversations`、`messages`（`UNIQUE(conversation_id, sequence)` 且级联删除，v2 幂等补齐 `response_model_id TEXT` 与 `duration_ms INTEGER`）、`agents`、`provider_configs`、`tool_settings`、`automation_jobs`、`automation_runs`、`usage_ledger`。
- **防 Reentrancy 事务铁律**：`SQLiteDatabase.inTransaction(_ body:)` 执行同步闭包（`BEGIN IMMEDIATE ... COMMIT / ROLLBACK`），**闭包内部绝对禁止 `await`**，从而杜绝 Swift `actor` 重入导致同一对话的 `sequence` 冲突或 `totalUsage` 统计错乱。
- **参数化绑定**：全部 SQL 值必须通过 `BindValue` / `sqlite3_bind_*` 绑定，禁止字符串拼接 SQL。

## 2. 数据仓库（`HarnessStore.swift`）

- `HarnessStore.open(url:)` 打开数据库并执行幂等的 `seedDefaults()`（按主键 `INSERT OR IGNORE` 写入 3 个内置 `AgentProfile`、13 个 `ProviderConfig`、11 个 `ToolSettingItem`，保证后续新增内置项时既能自动补齐又不会覆盖用户已有编辑）。
- `appendMessage(_:)` 在单次 `inTransaction` 内完成：校验对话存在性 → 读取 `MAX(sequence) + 1` → 插入消息（含 `response_model_id` 与 `duration_ms`）→ 累加更新 `conversations.total_*_tokens` 与 `total_estimated_cost_usd`；`forkConversation(sourceConversationID:upToMessageID:title:)` 在单次事务内按 `sequence <= target` 克隆消息前缀、元数据与累计用量生成新对话。
- `applyCompaction(conversationID:compactedMessageIDs:summary:)` 在单次 `inTransaction` 内将早期消息标记 `is_compacted = 1` 并更新 `compacted_summary` 与 `compacted_message_count`。

## 3. 多会话并发执行与取消安全（`AgentRunner.swift`）

- **会话级独立并发**：`activeTasks: [UUID: Task<AgentRunOutcome, Never>]` 按 `conversationID` 键控，多个对话可同时流式请求模型与执行工具，互不阻塞。
- **事件广播**：通过 `events() -> AsyncStream<AgentRunEvent>` 向 UI 推送 `.runStarted`、`.textDelta`、`.reasoningDelta`、`.toolCallStarted`、`.toolCallCompleted`、`.compacted`、`.titleUpdated`、`.messageFinalized`、`.runCompleted`、`.runCancelled`、`.runFailed`。
- **删除前必须取消**：UI 删除对话前必须 `await agentRunner.cancelRun(conversationID:)`，确保后台任务退出后再执行 `DELETE FROM conversations`（避免后台循环与 `ON DELETE CASCADE` 竞态）。
- **每轮执行流水线**：
  1. 持久化用户消息；
  2. 加载最新对话、`AgentProfile`、厂商配置与 `ToolSettingItem`；
  3. 调用 `ConversationCompactor.compactIfNeeded` 检查是否触发自动压缩；
  4. 仅加载 `is_compacted = 0` 的消息，若存在 `compactedSummary` 则作为摘要上下文系统消息置前；
  5. 流式调用 `llmClient.streamChat`（通过 `.responseModel` 捕获网关/上游实际回复模型，并用 `ContinuousClock` 记录单轮耗时 `durationMs`），若供应商未返回 `usage` 则使用 `resolveEffectiveUsage` 估算并记入 `usage_ledger`；
  6. 若返回工具调用且未超 `agent.maxToolIterations`，通过 `ToolRegistry.execute` 零弹窗直接执行并追加 `.tool` 消息进入下一轮；
  7. 首次回复完成后触发 `TitleGenerator.generateTitleIfNeeded`。

## 4. 自动压缩与标题生成（`ConversationCompactor.swift`, `TitleGenerator.swift`）

- **压缩不变式**：`ConversationCompactor.estimateTokens(messages:summary:)` **只统计 `!message.isCompacted` 的消息**（外加 `summary`），避免已压缩消息重复计入上下文导致每轮反复触发压缩。
- **不拆分工具调用对**：选择保留最近 `keepRecentCount`（默认 6）条消息时，若切分点落在 `.tool` 消息上，切分下标自动前移以保持 `assistant(tool_calls)` 与对应 `tool` 结果成对完整。
- **离线降级**：`llmClient` 不可用、无凭据或调用失败时，自动降级为确定性摘要 `extractiveFallbackSummary` 与本地标题截取 `TitleGenerator.fallbackTitle`（`<= 28` 字符，清理 Markdown 与换行）。

## 5. 性能与内存基准（`BenchmarkRunner.swift`）

`BenchmarkRunner.runAll` 度量：冷启动建库 + Seed 耗时、8 会话并发 SQLite WAL 读写吞吐量（ops/sec）、60 条长对话压缩延迟，以及通过 `mach_task_basic_info` 获取原生常驻内存（RSS MB），确认零 Node.js/Electron 运行时开销。
