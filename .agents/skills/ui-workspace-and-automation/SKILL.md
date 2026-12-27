---
name: ui-workspace-and-automation
description: 原生 macOS 26/27 无界限 SwiftUI 工作区架构（NavigationSplitView + .toolbar + .inspector Liquid Glass）、官方 lobe-icons 厂商图标、右侧项目目录树与编辑器、SwiftTerm 真实交互终端、GPT/Codex 扁平可展开模型选择器、左侧 Agent 角色切换与定时自动化。
---

# 原生 UI 工作区与定时自动化规范

## 1. 无界限 macOS 26/27 设计系统与窗口架构（`Sources/TietiezhiHarness/`）

- **`Theme/HarnessTheme.swift`**：彻底移除 `.harnessCard()`、嵌套卡片、`Capsule()` 胶囊与自定义 `WindowChromeConfigurator` / `WindowDragArea` 拖拽栏黑科技；仅保留极简深/浅自适应底色（`canvasBackground`、`subtleSurface`、`codeBlockBackground`、`userBubbleFill`、`selectedRowFill`、`hoverRowFill`）、极细分割线（`hairlineBorder`）、显式自适应文本色（`primaryText`/`secondaryText`/`tertiaryText`，避免 macOS 26 `.inspector` `NSGlassEffectView` 活力层导致文字对比度异常）及无界限按钮样式（`HarnessPrimaryButtonStyle` / `HarnessSecondaryButtonStyle` / `HarnessGhostButtonStyle`）。
- **`TietiezhiHarnessApp.swift`**：原生 macOS 26 `WindowGroup`（使用原生标题栏与最新红绿灯位置，不再使用 `.windowStyle(.hiddenTitleBar)`）；`CommandGroup(replacing: .appSettings)` 将 `⌘,` 与左下角「设置」统一路由至应用内居中设置弹窗（不再弹出独立 `Settings` 窗口）；通过 `HarnessAppDelegate` 确保直接从终端调用 `--smoke-ui`、`--benchmark`、`--render-preview <dir>` 时立即激活 `.regular` 窗口会话。
- **`AppViewModel.swift` & `AppViewModel+Projects.swift` & `Services/LiveModelFetcher.swift`**（`@MainActor`）：
  - **懒持久化草稿对话（`draftConversation`）与启动空对话清理**：点击「新建对话」仅在内存创建未落库草稿，同工作区重复点击不无限创建空对话；**仅在发送首条消息时才写入 SQLite 并出现在侧边栏**；应用正常启动时自动调用 `HarnessStore.pruneEmptyConversations()` 清理历史遗留的零消息空对话。
  - **通知与 MCP 配置（`AppViewModel+Settings.swift`、`Models/AppSettingsModels.swift`）**：持久化 `NotificationPreferences`（桌面完成通知、提示音与音量），在智能体完成/失败时按配置触发系统通知与提示音；`MCPConfigStore` 读写标准 `~/.tietiezhi/mcp.json`。
  - **零预装模型与显式供应商管理（`addedVendors`）**：初始状态不自动启用任何模型供应商；在设置中通过「+ 添加供应商」显式添加后才出现在模型选择器，并支持 `LiveModelFetcher` 调用 `/models` 实时拉取在线模型列表。
- **`Views/MainWorkspaceView.swift`、`Views/WorkspaceSidebarView.swift`、`Views/SidebarProjectRowView.swift`、`Views/CreateProjectSheetView.swift`、`Components/AnimatedFolderIcon.swift`、`Models/SidebarWorkspaceModel.swift`**：
  - **原生 `NavigationSplitView` + 无缝透明顶栏 + 统一无框纯图标工具按钮**：
    - 通过 `.toolbarBackgroundVisibility(.hidden, for: .windowToolbar)` + `.containerBackground(HarnessTheme.canvasBackground, for: .window)` + `SeamlessTitlebarBridge`（`titlebarAppearsTransparent = true`、`titlebarSeparatorStyle = .none`）彻底消除顶栏深色条、1px 分割线与 hover 变暗效果。
    - **侧边栏阻尼拖拽、丝滑收起展开与右侧内容惯性居中（`Components/SidebarMotionController.swift`）**：
      - `SidebarMotionController` + `SidebarResizeHandle`（右侧 `10pt` 透明边条，覆盖 `NSSplitView` 分割线）：以 120Hz 指数阻尼平滑更新侧栏宽度（`220...300pt`，非僵硬 1:1 跟手；静止时自动停表零 CPU 占用）；向左拖过 `220pt` 进入弹性预览区并随拖拽深度柔化侧栏内容，超过阈值平滑触发 `NSAnimationContext`（`0.36s / 0.38s` 三次贝塞尔曲线）收起与展开动画。
      - `CenterInertiaState`（`ChatView` 通过 `.coordinateSpace(name: "workspace-root")` 监听 `midX` 变化）：内置 120Hz 二阶阻尼弹簧物理积分器，在侧栏拖拽、全部收起或展开瞬间自动吸收水平位移跳变，并以分层刚度引导章鱼 Logo（`stiffness: 115`）、标题（`145`）、工作区标签（`175`）、输入框（`200`）与消息列（`170`）平滑过渡居中，杜绝瞬移。
    - **左右顶栏按钮样式完全统一（无框普通按钮）**：左侧栏移除系统独立圆形折叠按钮（注意：`.toolbar(removing: .sidebarToggle)` 必须放在 `.navigationSplitViewColumnWidth(min: 220, ideal: 244, max: 290)` **之前**，否则 macOS 26 `NavigationSplitView` 会丢失列宽约束并把侧边栏挤窄至 ~145pt，且禁止向侧边栏直接添加 `.toolbar { ToolbarItemGroup }` 以免触发 `>>` 溢出），改由 `WorkspaceSidebarView` 顶栏右侧统一渲染 `28×28` 无框普通按钮组 **`[🔍  ◫]`**（`14.5pt` `.secondary`、圆角 `7pt` hover 高亮）；右侧详情顶栏 `ToolbarItemGroup(placement: .primaryAction)`（`新建对话 (⌘N)`、`右侧项目文件 (⌘E)`、`内置浏览器 (⌘B)`、`交互式终端 (⌘J)`）与侧栏折叠态恢复按钮 `ToolbarItem(placement: .navigation)` 均通过 `.sharedBackgroundVisibility(.hidden)` 移除 Liquid Glass 胶囊底框，实现左右完全一致的极简无框图标按钮体验。
  - **双模式多项目 + 独立对话左侧栏（Liquid Glass + 统一 18px 左对齐栅格）**：
    - 顶栏右侧统一并排放置无框 **`🔍` 搜索对话（`⌘K`）** 与 **`◫` 隐藏/显示边栏**（无冗余品牌 Logo/Title）；主导航紧贴顶部且严格仅保留 **`新建对话`** 与 **`定时自动化`**。
    - **可折叠 `项目` 分区**：折叠态常显 `>`，展开态默认隐藏箭头、鼠标悬停分区标题行时平滑浮现 `⌄`（单 `chevron.right` `0°`/`90°` 旋转）；右侧操作按钮采用「**创建新项目**（`folder.badge.plus`，与新建对话 `+` 明确区分）」+「自定义边栏（`slider.horizontal.3`）」，平时隐藏、悬停分区标题行时平滑浮现（启用非默认筛选时自定义图标常显），且分区标题行固定高度 `26pt`：
      - **Antigravity 文件夹样式（默认）**：项目行无多余箭头，点击项目时通过 `AnimatedFolderIcon` 弹簧动画开合文件夹，并支持多目录工作区。
      - **OpenCode 项目图标样式**：自动探测项目本地图标（`ProjectLogoDiscoverer`）或渲染首字母徽章，并在子对话左侧绘制 1px 竖向引导线。
      - **拖拽隔离与对话移动（`SidebarProjectRowView.swift`、`SidebarConversationRowView.swift`）**：项目行与对话行均采用严格固定高度 **`30pt`**（`.frame(height: 30)`），确保悬停切出快捷按钮时零上下跳动；项目 `.onDrag` 严格绑定于项目标题行（160ms 防抖延迟 + 弹簧过渡），对话行拥有独立 `.onDrag`（支持将单条对话跨项目或拖至独立「对话」分区并持久化至 SQLite，绝不连带拖拽整个项目）；同时支持从 Finder 拖入文件夹。
      - **紧凑选中高亮与悬停快捷操作**：对话缩进置于选中高亮胶囊外侧（无过宽左前缀）；悬停对话显示「归档」与「`⋮` 更多」（重命名、固定对话/项目、`复制 >` 子菜单、归档、删除）；悬停项目显示「`⋮` 更多」（固定项目、复制名称/路径、重命名、项目设置、在「访达」中显示、删除项目）与「`+` 新建对话」；支持自定义边栏切换「显示已归档对话」。
    - **可折叠 `对话` 分区（Antigravity 独立对话）**：与 `项目` 分区行为完全一致（固定高度 `26pt`、折叠态常显 `>`、展开态悬停显示 `⌄`、右侧 `+` 新建独立对话按钮平时隐藏并在悬停标题行时平滑浮现），无冗余占位说明文字，运行于应用隔离虚拟目录（`~/Library/Application Support/TietiezhiHarness/ScratchWorkspace`）。
    - 底部为**通透整行**全宽 `设置` 入口（移除旧版 `● Codex CLI` 绿灯状态与分割线）。
  - **单行稳定右侧 `.inspector`（`Views/RightWorkspacePanelView.swift`、`Views/FileEditorView.swift`、`Components/CodeEditorTextView.swift`、`Components/SyntaxHighlighter.swift`）**：
    - 移除 `GeometryReader` 宽度阈值切换与 `.ignoresSafeArea` 叠加层，禁用 inspector/终端切换隐式动画，并使用不透明原生 AppKit `CodeEditorTextView`（`NSTextView`），彻底消除 macOS 26 `.inspector` 双重重影与抖动；内置 `SyntaxHighlighter` 支持 JSON、Swift、TS/JS、Python、Shell、YAML、Markdown、XML/HTML 实时语法高亮。
    - **反向布局（文件在左、目录树在右）**：打开文件后左侧展示高亮编辑器、右侧展示可折叠的 Material Icons 语义配色目录树（`Components/MaterialFolderIcon.swift` 复刻官方 Google Material Icons `folder`/`folder_open` SVG 路径，全局所有文件夹图标统一采用）。

## 2. 关键视图与组件

- **`Views/ChatView.swift` & `Components/ComposerTextView.swift` & `Components/MarkdownContentView.swift`**：
  - 空白新对话极简居中展示透明章鱼 `AppMascotView`、`今天想构建什么？` 与工作区/独立对话标签。
  - 底部浮动输入框使用原生 AppKit `ComposerTextView`（精确光标对齐、内容未超 `140pt` 零滚动条）；左下角并排集成固定 `15×15` 等宽图标槽的 **`AgentModeSelector`** 与 **`ModelSelectorPopover`**（未添加供应商时显示「选择模型」）。
- **`Components/VendorLogoView.swift`、`Components/ModelSelectorPopover.swift` & `Components/AgentModeSelector.swift`**：采用现代 `NSImage(size:flipped:drawingHandler:)` 渲染高清 16×16 官方 `lobe-icons` 菜单图标，通过 `popUpMenuAboveAnchor` **向上弹出**原生 macOS 26 级联菜单，悬停支持思考的模型时在右侧展开思考等级子菜单。
- **`Views/TerminalDrawerView.swift` & `Views/BrowserView.swift`**：
  - 底部 `VSplitView` 抽屉仅在顶边保留 1 条细分割线，标题栏与 `SwiftTerm` `LocalProcessTerminalView` 统一无缝暗色底色；终端选区采用柔和半透明白（`white alpha 0.24`），光标为纯白闪烁竖线（`\u{1B}[5 q`）。
  - 内置浏览器默认打开**零网络内置起始页**（提供 `localhost:3000`/`5173`/`8080` 及常用开发文档一键入口，可在「设置 → 常规」自定义默认主页），不再默认强制加载 GitHub。
- **`Views/SettingsView.swift`、`Views/SettingsGeneralView.swift`、`Views/SettingsNotificationAndMCPViews.swift`、`Views/SettingsProvidersAndAgentsViews.swift` & `Views/SettingsProjectAndSkillsViews.swift`**：
  - 对标 Antigravity 的**大号应用内居中设置弹窗**（最大 `960×680`，点击遮罩、`Esc` 或右上角 `✕` 关闭；左侧固定 `224px` 不可折叠栏 + 顶部微圆角（`8pt`）`🔍 搜索设置`，左右区域仅以色块自然过渡、所有设置页面内部彻底移除分割线；同区域按钮统一采用等高 `30pt` 规范样式；全部 7 个页面共享同一 `SettingsPageTemplate` 模板，标题/单行副标题/右侧按钮像素级对齐且顶部 `24pt` 渐隐滚动）。
  - **偏好设置 + 全局配置 + 项目分层结构**（暂不包含外观与语音）：
    - `偏好设置`：`常规`（自动标题生成与专用「标题生成模型」选择、发送快捷键 `Enter` / `⌘+Enter`、内置浏览器默认主页）、`通知`（智能体完成通知、提示音与音量滑块、跳转 macOS 系统通知设置）。
    - `全局配置`：`供应商`、`智能体`（内置 Osaurus 5 智能体团队 `Build`/`Plan`/`Scout`/`Keeper`/`Courier`，对话选择器文案统一为「智能体」不含「模式」，每个智能体可独立勾选工具集）、`技能`（`~/.tietiezhi/skills/*/SKILL.md`）、`MCP 与工具`（`~/.tietiezhi/mcp.json` + 核心 5 工具 + 网页与研究 + macOS 原生应用工具）。
    - `项目`：列出所有已添加的 `SidebarProject`，点入可管理该项目的工作区目录、项目专属 `.agents/skills/*/SKILL.md` 及项目级工具覆盖开关。

## 3. 定时自动化与 Cron 调度（`CronParser.swift`, `AutomationScheduler.swift`, `AutomationsView.swift`）

- **`CronParser`**：支持 `.interval(seconds:)`、`.daily(hour:minute:)`、`.weekly(weekday:hour:minute:)` 与 5 段标准 `.cron(expression:)`（`*`、`*/n`、`a-b`、`a,b`），严格返回 `> now` 的下一次触发时间；格式非法时抛出具象化 `CronParseError`。
- **`AutomationScheduler`**（`actor`）：防重入锁 `activeJobIDs: Set<UUID>` 与防睡眠积压连发推进；每次触发或 `triggerNow(jobID:)` 创建关联 `Conversation` 与 `AutomationRunLog` 并执行配置提示词、Agent、厂商、模型与思考等级。
