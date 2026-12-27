---
name: ui-workspace-and-automation
description: 原生 macOS 26/27 无界限 SwiftUI 工作区架构（NavigationSplitView + .toolbar + .inspector Liquid Glass）、官方 lobe-icons 厂商图标、右侧项目目录树与编辑器、SwiftTerm 真实交互终端、GPT/Codex 扁平可展开模型选择器、左侧 Agent 角色切换与定时自动化。
---

# 原生 UI 工作区与定时自动化规范

## 1. 无界限 macOS 26/27 设计系统与窗口架构（`Sources/TietiezhiHarness/`）

- **`Theme/HarnessTheme.swift`**：彻底移除 `.harnessCard()`、嵌套卡片、`Capsule()` 胶囊与自定义 `WindowChromeConfigurator` / `WindowDragArea` 拖拽栏黑科技；仅保留极简深/浅自适应底色（`canvasBackground`、`subtleSurface`、`codeBlockBackground`、`userBubbleFill`、`selectedRowFill`、`hoverRowFill`）、极细分割线（`hairlineBorder`）、显式自适应文本色（`primaryText`/`secondaryText`/`tertiaryText`，避免 macOS 26 `.inspector` `NSGlassEffectView` 活力层导致文字对比度异常）及无界限按钮样式（`HarnessPrimaryButtonStyle` / `HarnessSecondaryButtonStyle` / `HarnessGhostButtonStyle`）。
- **`TietiezhiHarnessApp.swift`**：原生 macOS 26 `WindowGroup`（使用原生标题栏与最新红绿灯位置，不再使用 `.windowStyle(.hiddenTitleBar)`）；`CommandGroup(replacing: .appSettings)` 将 `⌘,` 与左下角「设置」统一路由至应用内居中设置弹窗（不再弹出独立 `Settings` 窗口）；通过 `HarnessAppDelegate` 确保直接从终端调用 `--smoke-ui`、`--benchmark`、`--render-preview <dir>` 时立即激活 `.regular` 窗口会话。
- **`AppViewModel.swift` & `AppViewModel+Projects.swift` & `Services/LiveModelFetcher.swift`**（`@MainActor`）：
  - **懒持久化草稿对话（`draftConversation`）**：点击「新建对话」仅在内存创建未落库草稿，同工作区重复点击不无限创建空对话；**仅在发送首条消息时才写入 SQLite 并出现在侧边栏**。
  - **零预装模型与显式供应商管理（`addedVendors`）**：初始状态不自动启用任何模型供应商；在设置中通过「+ 添加供应商」显式添加后才出现在模型选择器，并支持 `LiveModelFetcher` 调用 `/models` 实时拉取在线模型列表。
- **`Views/MainWorkspaceView.swift`、`Views/WorkspaceSidebarView.swift`、`Views/SidebarProjectRowView.swift`、`Views/CreateProjectSheetView.swift`、`Components/AnimatedFolderIcon.swift`、`Models/SidebarWorkspaceModel.swift`**：
  - **原生 `NavigationSplitView` + 无缝透明顶栏**：通过 `.toolbarBackgroundVisibility(.hidden, for: .windowToolbar)` + `.containerBackground(HarnessTheme.canvasBackground, for: .window)` + `SeamlessTitlebarBridge`（`titlebarAppearsTransparent = true`、`titlebarSeparatorStyle = .none`）彻底消除顶栏深色条、1px 分割线与 hover 变暗效果；右上角工具栏保留 `新建对话 (⌘N)`、`右侧项目文件 (⌘E)`、`内置浏览器 (⌘B)`、`交互式终端 (⌘J)`。
  - **双模式多项目 + 独立对话左侧栏（Liquid Glass + 统一 18px 左对齐栅格）**：
    - 顶栏右侧紧邻侧边栏开关放置 **`🔍` 搜索对话（`⌘K`）**（无冗余品牌 Logo/Title）；主导航紧贴顶部且严格仅保留 **`新建对话`** 与 **`定时自动化`**。
    - **可折叠 `项目` 分区**（仅收起时显示 `>`，展开时不显示多余向下箭头；右侧提供 **`+`** 弹出统一 `创建项目` 弹窗，以及 **`slider.horizontal.3`** 自定义边栏菜单）：
      - **Antigravity 文件夹样式（默认）**：项目行无多余箭头，点击项目时通过 `AnimatedFolderIcon` 弹簧动画开合文件夹，并支持多目录工作区。
      - **OpenCode 项目图标样式**：自动探测项目本地图标（`ProjectLogoDiscoverer`）或渲染首字母徽章，并在子对话左侧绘制 1px 竖向引导线。
      - 项目拖拽排序内置 **160ms 防抖延迟与弹簧过渡动画**（`ProjectDragCoordinator`）并带薄荷绿插入线提示，同时支持从 Finder 拖入文件夹。
    - **可折叠 `对话` 分区（Antigravity 独立对话）**：仅收起时显示 `>`，无冗余占位说明文字，运行于应用隔离虚拟目录（`~/Library/Application Support/TietiezhiHarness/ScratchWorkspace`）。
    - 底部为**通透整行**全宽 `设置` 入口（移除旧版 `● Codex CLI` 绿灯状态与分割线）。
  - **单行压缩右侧 `.inspector`（`Views/RightWorkspacePanelView.swift`）**：文件夹标题与添加按钮直接整合进顶部 52px 栏左侧（与右上角 4 图标工具栏同行、零第二行标题栏与冗余关闭按钮）。

## 2. 关键视图与组件

- **`Views/ChatView.swift` & `Components/ComposerTextView.swift` & `Components/MarkdownContentView.swift`**：
  - 空白新对话极简居中展示透明章鱼 `AppMascotView`、`今天想构建什么？` 与工作区/独立对话标签。
  - 底部浮动输入框使用原生 AppKit `ComposerTextView`（精确光标对齐、内容未超 `140pt` 零滚动条）；左下角并排集成固定 `15×15` 等宽图标槽的 **`AgentModeSelector`** 与 **`ModelSelectorPopover`**（未添加供应商时显示「选择模型」）。
- **`Components/VendorLogoView.swift`、`Components/ModelSelectorPopover.swift` & `Components/AgentModeSelector.swift`**：采用现代 `NSImage(size:flipped:drawingHandler:)` 渲染高清 16×16 官方 `lobe-icons` 菜单图标，通过 `popUpMenuAboveAnchor` **向上弹出**原生 macOS 26 级联菜单，悬停支持思考的模型时在右侧展开思考等级子菜单。
- **`Views/TerminalDrawerView.swift` & `Views/BrowserView.swift`**：底部 `VSplitView` 抽屉仅在顶边保留 1 条细分割线，标题栏与 `SwiftTerm` `LocalProcessTerminalView` 统一无缝暗色底色（无双分割线、无绿灯）。
- **`Views/SettingsView.swift`、`Views/SettingsProvidersAndAgentsViews.swift` & `Views/SettingsProjectAndSkillsViews.swift`**：
  - 对标 Antigravity 的**应用内居中设置弹窗**（点击背景、`Esc` 或右上角 `✕` 关闭；左侧固定 `216px` 不可折叠栏 + 顶部 `🔍 搜索设置` 实时筛选；无侧栏折叠按钮、无漂浮窗体标题栏）。
  - **全局 + 项目两层分层结构**：
    - `全局配置`：`供应商与模型`（显式 `+ 添加供应商`、无预装模型、在线拉取 `/models`）、`Agent`（`Build` / `Plan` 固定 `15×15` 等宽图标槽 + 系统提示词与工具集）、独立 `Skills`（`~/.tietiezhi/skills/*/SKILL.md` 扫描、新建与编辑）、`Tools`（仅保留全局工具开关与参数，彻底移除手动系统授权面板与用户不可见的「诊断与性能」页，TCC 权限仅在工具实际执行时按需触发）。
    - `项目`：列出所有已添加的 `SidebarProject`，点入可管理该项目的工作区目录、项目专属 `.agents/skills/*/SKILL.md` 及项目级 `Tools` 覆盖开关（`SidebarProject.disabledToolIDs`）。

## 3. 定时自动化与 Cron 调度（`CronParser.swift`, `AutomationScheduler.swift`, `AutomationsView.swift`）

- **`CronParser`**：支持 `.interval(seconds:)`、`.daily(hour:minute:)`、`.weekly(weekday:hour:minute:)` 与 5 段标准 `.cron(expression:)`（`*`、`*/n`、`a-b`、`a,b`），严格返回 `> now` 的下一次触发时间；格式非法时抛出具象化 `CronParseError`。
- **`AutomationScheduler`**（`actor`）：防重入锁 `activeJobIDs: Set<UUID>` 与防睡眠积压连发推进；每次触发或 `triggerNow(jobID:)` 创建关联 `Conversation` 与 `AutomationRunLog` 并执行配置提示词、Agent、厂商、模型与思考等级。
