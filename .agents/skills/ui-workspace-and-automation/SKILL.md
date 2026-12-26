---
name: ui-workspace-and-automation
description: 原生 SwiftUI 工作区界面架构、会话级流式缓冲、文件浏览与编辑、PTY 终端抽屉、WKWebView 内置浏览器、设置面板及定时自动化调度。
---

# 原生 UI 工作区与定时自动化规范

## 1. 主工作区与状态管理（`Sources/TietiezhiHarness/`）

- **`TietiezhiHarnessApp.swift`**：原生 macOS SwiftUI 应用入口，装配 `HarnessStore`、`AgentRunner`、`AutomationScheduler` 与 `AppViewModel`。
- **`AppViewModel.swift`**（`@MainActor`）：
  - 订阅 `AgentRunner.events()` 与 `AutomationScheduler`。
  - **按 `conversationID` 隔离流式缓冲**：分别维护 `streamingTextByConversation: [UUID: String]`、`streamingReasoningByConversation: [UUID: String]` 与 `activeToolCallsByConversation: [UUID: [ToolCallRecord]]`（正文增量、思考增量、当前工具调用），在用户切换侧边栏对话时不会丢失后台并发会话的实时输出。
  - 停止与删除对话时先 `await agentRunner.cancelRun(conversationID:)`，再更新或删除数据。
  - 基于当前选中的 `ModelDescriptor` 与 `Conversation.totalUsage` 实时计算 `UsageQuotaMetrics`（上下文占用率、输入/输出/思考 Token 及估算费用）。
- **`MainWorkspaceView.swift`**：`NavigationSplitView` 布局：
  - 左侧边栏：工作区目录切换器（`NSOpenPanel`）、`对话 | 文件` 分段切换（对话列表支持搜索、新建、厂商徽章、运行态指示与删除；文件模式接入 `FileBrowserSidebarView`），底部快捷入口直达 `终端 (⌘J)`、`内置浏览器 (⌘B)`、`定时自动化`、`设置 (⌘,)`。
  - 右侧工作区：顶部栏展示主视图切换 + `ModelSelectorPopover`（含 `VendorLogoView`、Agent 选择、模型选择、思考等级切换）+ `TokenUsageMeterView`；中间区域展示 `ChatView` / `FileEditorView` / `BrowserView` / `AutomationsView`；底部为可折叠 `TerminalDrawerView`。

## 2. 关键视图与组件

- **`VendorLogoView.swift`**：使用 SwiftUI `Canvas`/`Shape` 为全部 13 个 `VendorID` 绘制高分辨率矢量 Logo，无外部图片网络加载依赖。
- **`ModelSelectorPopover.swift` & `TokenUsageMeterView.swift`**：展示厂商 Logo、Agent 预设（决定系统提示词与可用工具）、模型与思考等级选择器，以及实时上下文占用进度条和 Token/费用明细。
- **`FileBrowserSidebarView.swift` & `FileEditorView.swift`**：异步离主线程懒加载目录子项（默认跳过 `.git` / `.build` / `node_modules`）；编辑器防护二进制文件与 `> 1 MB` 大文件，支持脏状态追踪与 `⌘S` 保存。
- **`TerminalDrawerView.swift`**：绑定 `PTYSession`，支持命令输入、`Ctrl+C` 中断、清屏与终端尺寸同步。
- **`BrowserView.swift`**：基于系统 `WebKit`（`WKWebView` + `NSViewRepresentable`），提供地址栏、前进/后退/刷新与加载进度指示（0 KB 额外包体）。
- **`SettingsView.swift`**：4 个原生标签页：
  1. 厂商与凭据（Base URL、鉴权偏好、应用 Keychain 保存/清除、CLI 凭据发现状态实时预览）
  2. Agent 与提示词（新建/编辑/删除自定义 Agent、系统提示词编辑、默认模型/思考等级与迭代上限）
  3. 工具集与 macOS 集成（开关 11 个内置工具、配置 `maxReadBytes`/`shellTimeoutSeconds`/`defaultCalendarName`/`defaultReminderList` 及显式系统权限状态检测）
  4. 诊断与性能基准（一键运行 `BenchmarkRunner` 查看冷启动、WAL 并发、压缩耗时及常驻内存）

## 3. 定时自动化与 Cron 调度（`CronParser.swift`, `AutomationScheduler.swift`, `AutomationsView.swift`）

- **`CronParser`**：支持 `.interval(seconds:)`、`.daily(hour:minute:)`、`.weekly(weekday:hour:minute:)` 与 5 段标准 `.cron(expression:)`（`*`、`*/n`、`a-b`、`a,b`），严格返回 `> now` 的下一次触发时间；格式非法时抛出具象化 `CronParseError`。
- **`AutomationScheduler`**（`actor`）：
  - 防重入锁：`activeJobIDs: Set<UUID>` 确保同一任务不会重叠执行。
  - 防睡眠积压连发：在派发任务前先将 `nextRunAt` 推进至严格 `> now` 的未来时间点。
  - 会话联动：每次触发或 `triggerNow(jobID:)` 均创建并持久化关联 `Conversation`（写入 `AutomationJob.lastConversationID` 与 `AutomationRunLog.conversationID`），再通过 `AgentRunner.runPromptAndAwait` 执行配置的提示词、Agent、厂商、模型与思考等级。
