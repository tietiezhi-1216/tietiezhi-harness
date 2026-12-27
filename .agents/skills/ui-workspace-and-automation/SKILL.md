---
name: ui-workspace-and-automation
description: 原生 macOS 26/27 无界限 SwiftUI 工作区架构（NavigationSplitView + .toolbar + .inspector Liquid Glass）、官方 lobe-icons 厂商图标、右侧项目目录树与编辑器、SwiftTerm 真实交互终端、GPT/Codex 扁平可展开模型选择器、左侧 Agent 角色切换与定时自动化。
---

# 原生 UI 工作区与定时自动化规范

## 1. 无界限 macOS 26/27 设计系统与窗口架构（`Sources/TietiezhiHarness/`）

- **`Theme/HarnessTheme.swift`**：彻底移除 `.harnessCard()`、嵌套卡片、`Capsule()` 胶囊与自定义 `WindowChromeConfigurator` / `WindowDragArea` 拖拽栏黑科技；仅保留极简深/浅自适应底色（`canvasBackground`、`subtleSurface`、`codeBlockBackground`、`userBubbleFill`、`selectedRowFill`、`hoverRowFill`）、极细分割线（`hairlineBorder`）、显式自适应文本色（`primaryText`/`secondaryText`/`tertiaryText`，避免 macOS 26 `.inspector` `NSGlassEffectView` 活力层导致文字对比度异常）及无界限按钮样式（`HarnessPrimaryButtonStyle` / `HarnessSecondaryButtonStyle` / `HarnessGhostButtonStyle`）。
- **`TietiezhiHarnessApp.swift`**：原生 macOS 26 `WindowGroup` 与 `Settings`（使用原生标题栏与最新红绿灯位置，不再使用 `.windowStyle(.hiddenTitleBar)`）；通过 `HarnessAppDelegate` 确保直接从终端调用 `--smoke-ui`、`--benchmark`、`--render-preview <dir>` 时立即激活 `.regular` 窗口会话。
- **`AppViewModel.swift`**（`@MainActor`）：
  - 订阅 `AgentRunner.events()` 与 `AutomationScheduler`，按 `conversationID` 隔离流式缓冲。
  - `rightInspectorMode: RightInspectorMode?`（`.files` / `.browser`，初始 `nil`）、`isSearchPopoverPresented`（`⌘K`）、`isTerminalDrawerVisible`（`⌘J`）、`isShowingAutomations` 以及 `isShowingActiveUsage`（仅在当前对话已有消息或正在运行时返回 `true`）。
- **`Views/MainWorkspaceView.swift` & `Views/WorkspaceSidebarView.swift`**：
  - **原生 `NavigationSplitView` + 统一 `.toolbar`**：右上角工具栏统一对齐放置 `搜索对话 (⌘K)`、`新建对话 (⌘N)`、`右侧项目文件 (⌘E)`、`内置浏览器 (⌘B)`、`交互式终端 (⌘J)`，无拖拽栏阴影遮挡问题。
  - **极简左侧栏（Liquid Glass + 统一 18px 左对齐栅格）**：顶部左上角展示透明章鱼图标 + `Tietiezhi Harness` 应用标题；下方固定仅保留 **`新建对话`** 与 **`定时自动化`** 两项主导航（`Agent 与技能` 位于设置面板）；工作区目录标题与历史对话列表沿同一 18px 图标列精准对齐（禁用 `.scrollEdgeEffectStyle(.none, for: .all)` 防止 `NSScrollPocket` 遮挡）；底部仅留无分割线的 `设置` 与就绪凭据状态。
  - **右侧 `.inspector`（`Views/RightWorkspacePanelView.swift`）**：项目目录树（`FileBrowserSidebarView`，自动跳过 `.git` 文件/目录、`.build`、`node_modules`、`.worktrees`）与 `FileEditorView`（宽屏并排、窄屏一键切换）以及 `BrowserView` 全部收纳于右侧按需展开面板。

## 2. 关键视图与组件

- **`Views/ChatView.swift` & `Components/ComposerTextView.swift` & `Components/MarkdownContentView.swift`**：
  - 空白新对话极简居中展示透明章鱼 `AppMascotView`（无白底外框）、`今天想构建什么？` 与工作区目录切换按钮（**零卡片、不展示上下文额度**）。
  - 助手回复采用无冗余外框的排版本文 + 原生 `MarkdownContentView`、极简折叠思考块与单行工具记录。
  - 底部浮动输入框使用原生 AppKit `ComposerTextView`（在 `NSTextView.textContainerOrigin` 同坐标绘制占位符确保光标 100% 对齐，内容未超 `140pt` 时关闭 `hasVerticalScroller` 杜绝预设滚动条）；底部左侧并排集成 **`AgentModeSelector`**（默认内置 `Build` 执行与 `Plan` 规划两个 Agent，对话前后均可切换）与 **`ModelSelectorPopover`**；右侧仅在对话开始后显示无胶囊 `TokenUsageMeterView`。
- **`Components/VendorLogoView.swift`**：使用打包在 `Bundle.module` 内的 `lobehub/lobe-icons`（MIT）官方 640×640 PNG 资产（支持深/浅双色自适应与 `NSMenuItem` 高清缩略图），零外框、无手绘近似矢量。
- **`Components/ModelSelectorPopover.swift` & `Components/AgentModeSelector.swift`**：基于原生 macOS 26 级联 `NSMenu`（无滚动条、Liquid Glass 材质），模型选择器**严格只展示已添加/已启用 API 或本地 CLI 的厂商**（`enabledModelVendors`，本地 Ollama 默认关闭需在设置显式开启），鼠标悬停支持思考的模型时在**右侧原生子菜单**展开对应思考等级。
- **`Views/TerminalDrawerView.swift` & `Views/BrowserView.swift`**：底部 `VSplitView` 抽屉内嵌 `SwiftTerm` `LocalProcessTerminalView` 直接键入操控 `/bin/zsh -l`；右侧 `WKWebView` 内置浏览器支持选中文本直接引用到对话。
- **`Views/SettingsView.swift` & `Views/SettingsProvidersAndAgentsViews.swift` & `Views/AutomationsView.swift`**：原生 macOS 26 `NavigationSplitView` 设置窗口，彻底无卡片、无胶囊，以 `Divider()` 细线与留白分隔，包含 `厂商与凭据`、`Agent 与技能`（含本地 `.agents/skills/` 列表）、`工具与 macOS`、`诊断与性能` 四个分区；所有滚动容器均隐藏浮动滚动条以免遮挡文字。

## 3. 定时自动化与 Cron 调度（`CronParser.swift`, `AutomationScheduler.swift`, `AutomationsView.swift`）

- **`CronParser`**：支持 `.interval(seconds:)`、`.daily(hour:minute:)`、`.weekly(weekday:hour:minute:)` 与 5 段标准 `.cron(expression:)`（`*`、`*/n`、`a-b`、`a,b`），严格返回 `> now` 的下一次触发时间；格式非法时抛出具象化 `CronParseError`。
- **`AutomationScheduler`**（`actor`）：防重入锁 `activeJobIDs: Set<UUID>` 与防睡眠积压连发推进；每次触发或 `triggerNow(jobID:)` 创建关联 `Conversation` 与 `AutomationRunLog` 并执行配置提示词、Agent、厂商、模型与思考等级。
