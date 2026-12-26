---
name: ui-workspace-and-automation
description: 原生 SwiftUI 工作区界面架构（Codex/Antigravity 风格设计系统与布局）、会话级流式缓冲、Markdown 渲染、可展开项目文件树与右侧编辑器、PTY 终端抽屉、WKWebView 内置浏览器、分栏设置面板及定时自动化调度。
---

# 原生 UI 工作区与定时自动化规范

## 1. 设计系统与窗口架构（`Sources/TietiezhiHarness/`）

- **`Theme/HarnessTheme.swift`**：统一的深/浅色自适应视觉 Token（`canvasBackground`、`sidebarBackground`、`elevatedSurface`、`secondarySurface`、`codeBlockBackground`、`selectedRowFill`、`hairlineBorder`、`structuralDivider`、`mintAccent` 及高对比单色主按钮 `HarnessPrimaryButtonStyle` / `HarnessSecondaryButtonStyle` / `HarnessIconToggleStyle` / `.harnessCard()`）。使用 `WindowChromeConfigurator` 与 `WindowDragArea` 实现透明统一标题栏（`.windowStyle(.hiddenTitleBar)`）。
- **`TietiezhiHarnessApp.swift`**：原生 macOS SwiftUI 应用入口，支持 `--smoke-ui`、`--benchmark` 与 `--render-preview <dir>`（调用 `Diagnostics/UIPreviewRenderer.swift` 离线渲染深/浅色主界面、对话+编辑器分栏与设置页，供人工或 Agent 无屏幕录制权限自检 UI）。
- **`AppViewModel.swift`**（`@MainActor`）：
  - 订阅 `AgentRunner.events()` 与 `AutomationScheduler`。
  - **按 `conversationID` 隔离流式缓冲**：维护 `streamingTextByConversation`、`streamingReasoningByConversation`、`activeToolCallsByConversation`，切换侧边栏对话不丢后台并发流。
  - **按需副面板状态**：`isSidebarVisible`（`⌘\`）、`rightInspectorMode: RightInspectorMode?`（`.editor` / `.browser`，初始 `nil` 不占主屏）、`isShowingAutomations` 与 `isTerminalDrawerVisible`（`⌘J`）。
- **`Views/MainWorkspaceView.swift` & `Views/WorkspaceSidebarView.swift`**：对标 Codex Desktop / Antigravity / Claude Desktop 的三段式克制布局：
  - **统一左侧边栏（252px）**：顶部与红绿灯融合并保留折叠/新建图标 → 顶部扁平导航（`新建对话`、`定时自动化`、`Agent 与技能`）→ **可展开项目工作区（`项目`）**（内含对话列表与可折叠的 `项目文件` 递归目录树）→ 极简单行底栏（`设置` + 厂商凭据状态胶囊）。
  - **极简顶栏（44px）**：仅展示当前对话标题、工作区目录胶囊、不截断的紧凑环形 `TokenUsageMeterView`，以及右侧三个按需图标开关（文件编辑器、内置浏览器 `⌘B`、终端抽屉 `⌘J`）。模型/Agent 选择器仅保留在输入框内，绝不重复堆叠。
  - **主对话台与按需副面板**：默认纯净居中对话流（`maxWidth: 780`），点击侧边栏文件或顶栏按钮后才平滑展开右侧 `FileEditorView` / `BrowserView`（`HSplitView`）或底部 `TerminalDrawerView`（`VSplitView`）。

## 2. 关键视图与组件

- **`Views/ChatView.swift` & `Components/MarkdownContentView.swift`**：
  - 空白新对话居中展示 `AppMascotView`（白底小章鱼）、极简标题、工作区切换胶囊与 3 张快捷建议卡。
  - 助手回复采用无冗余外框的排版本文 + 原生 `MarkdownContentView`（标题、列表、引用、行内样式及带语言标识和一键复制的代码块卡片）、可折叠思考过程与单行紧凑工具调用胶囊。
  - 底部为居中悬浮圆角输入框卡片（按行数动态伸缩，内置占位符、`ModelSelectorPopover` 单行胶囊、`⌘↵` 与圆形单色发送/停止按钮）。
- **`Components/VendorLogoView.swift`**：使用 SwiftUI `Canvas` 为 13 个 `VendorID` 绘制高分辨率矢量 Logo，并为深/浅色模式自适应配色（保证 `moonshot`/`xai`/`ollama` 在暗黑模式下同样清晰锐利）。
- **`Components/ModelSelectorPopover.swift` & `Components/TokenUsageMeterView.swift`**：输入框内单行选择器弹出 Agent、厂商网格、模型列表与 6 档思考等级；顶栏紧凑圆环点击展开完整 Token/费用明细。
- **`Views/FileBrowserSidebarView.swift` & `Views/FileEditorView.swift`**：内嵌于侧边栏项目节点下的异步懒加载目录树（跳过 `.git`/`.build`/`node_modules`/`.worktrees`）；右侧编辑器防护二进制与 `> 1 MB` 大文件，支持多标签、`⌘S` 保存与一键关闭。
- **`Views/TerminalDrawerView.swift` & `Views/BrowserView.swift`**：暗色原生 `PTYSession` 终端抽屉（`^C`/清屏/重启/关闭）与基于系统 `WKWebView` 的零额外包体内置浏览器（支持选中文本引用到对话）。
- **`Views/SettingsView.swift` & `Views/SettingsProvidersAndAgentsViews.swift`**：现代 macOS 左侧导航分栏（`860×580`，中性选中态，无默认蓝块），包含 `厂商与凭据`、`Agent 与提示词`、`工具与 macOS`、`诊断与性能` 四个分区。

## 3. 定时自动化与 Cron 调度（`CronParser.swift`, `AutomationScheduler.swift`, `AutomationsView.swift`）

- **`CronParser`**：支持 `.interval(seconds:)`、`.daily(hour:minute:)`、`.weekly(weekday:hour:minute:)` 与 5 段标准 `.cron(expression:)`（`*`、`*/n`、`a-b`、`a,b`），严格返回 `> now` 的下一次触发时间；格式非法时抛出具象化 `CronParseError`。
- **`AutomationScheduler`**（`actor`）：防重入锁 `activeJobIDs: Set<UUID>` 与防睡眠积压连发推进；每次触发或 `triggerNow(jobID:)` 创建关联 `Conversation` 与 `AutomationRunLog` 并执行配置提示词、Agent、厂商、模型与思考等级。
