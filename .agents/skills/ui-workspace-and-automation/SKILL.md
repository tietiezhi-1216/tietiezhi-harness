---
name: ui-workspace-and-automation
description: 原生 macOS 26/27 无界限 SwiftUI 工作区架构（NavigationSplitView + .toolbar + .inspector Liquid Glass）、官方 lobe-icons 厂商图标、右侧项目目录树与编辑器、SwiftTerm 真实交互终端、GPT/Codex 扁平可展开模型选择器、左侧 Agent 角色切换与定时自动化。
---

# 原生 UI 工作区与定时自动化规范

## 1. 无界限 macOS 26/27 设计系统与窗口架构（`Sources/TietiezhiHarness/`）

- **`Theme/HarnessTheme.swift`**：彻底移除 `.harnessCard()`、嵌套卡片、`Capsule()` 胶囊与自定义 `WindowChromeConfigurator` / `WindowDragArea` 拖拽栏黑科技；仅保留极简深/浅自适应底色（`canvasBackground`、`subtleSurface`、`codeBlockBackground`、`userBubbleFill`、`selectedRowFill`、`hoverRowFill`）、极细分割线（`hairlineBorder`）、显式自适应文本色（`primaryText`/`secondaryText`/`tertiaryText`，避免 macOS 26 `.inspector` `NSGlassEffectView` 活力层导致文字对比度异常）及无界限按钮样式（`HarnessPrimaryButtonStyle` / `HarnessSecondaryButtonStyle` / `HarnessGhostButtonStyle` / `HarnessNoPressFeedbackButtonStyle`）。
- **`TietiezhiHarnessApp.swift`**：原生 macOS 26 `WindowGroup`（使用原生标题栏与最新红绿灯位置，不再使用 `.windowStyle(.hiddenTitleBar)`）；`CommandGroup(replacing: .appSettings)` 将 `⌘,` 与左下角「设置」统一路由至应用内居中设置弹窗（不再弹出独立 `Settings` 窗口）；通过 `HarnessAppDelegate` 确保直接从终端调用 `--smoke-ui`、`--benchmark`、`--render-preview <dir>` 时立即激活 `.regular` 窗口会话。
- **`AppViewModel.swift` & `AppViewModel+Projects.swift` & `Services/LiveModelFetcher.swift`**（`@MainActor`）：
  - **懒持久化草稿对话（`draftConversation`）与启动空对话清理**：点击「新建对话」仅在内存创建未落库草稿，同工作区重复点击不无限创建空对话；**仅在发送首条消息时才写入 SQLite 并出现在侧边栏**；应用正常启动时自动调用 `HarnessStore.pruneEmptyConversations()` 清理历史遗留的零消息空对话。
  - **通知与 MCP 配置（`AppViewModel+Settings.swift`、`Models/AppSettingsModels.swift`）**：持久化 `NotificationPreferences`（桌面完成通知、提示音与音量），在智能体完成/失败时按配置触发系统通知与提示音；`MCPConfigStore` 读写标准 `~/.tietiezhi/mcp.json`。
  - **零预装模型与显式供应商管理（`addedVendors`）**：初始状态不自动启用任何模型供应商；在设置中通过「+ 添加供应商」显式添加后才出现在模型选择器，并支持 `LiveModelFetcher` 调用 `/models` 实时拉取在线模型列表。
- **`Views/MainWorkspaceView.swift`、`Views/WorkspaceSidebarView.swift`、`Views/SidebarProjectRowView.swift`、`Views/CreateProjectSheetView.swift`、`Components/AnimatedFolderIcon.swift`、`Models/SidebarWorkspaceModel.swift`**：
  - **纯 SwiftUI 三栏弹性工作区 + 原生无框 `NSToolbarItem` 统一 52pt 顶栏（`Views/WorkspaceTitlebarView.swift`、`Views/SeamlessTitlebarBridge.swift`）**：
    - 移除中栏 AppKit `VSplitView` 与 SwiftUI `.toolbar { ToolbarSpacer(.flexible) }`，外层 `GeometryReader` 统一 `.ignoresSafeArea(.container, edges: .top)`，左栏顶部留 `Color.clear.frame(height: 52)` 承载背板与 `1px` 竖线，**中栏与右侧面板（`MainWorkspaceView` / `RightWorkspacePanelView` / `BrowserView`）顶部均使用 `Color.clear.frame(height: 53)`（`52pt + 1pt`）避开 macOS 26 标题栏安全区边界，防止顶部 `ScrollView`（`HostingScrollView`）向上扩张并自动挂载 `BackdropView` / `NSScrollPocket` 导致悬停或滚动时顶栏变灰与出现 1px 底线**；中栏底部终端抽屉由纯 SwiftUI `VStack` + `TerminalResizeHandle`（`.resizeUpDown`）拖拽调高，`ChatView` 背景显式使用 `ignoresSafeAreaEdges: []`。
    - **严禁将顶部可交互按钮或 `TextField` 放在 `contentView` 并覆盖在 `ToolbarSpacer(.flexible)` 或 0 项 `NSToolbar` 下方**（AppKit `NSToolbarItemViewer` / `NSToolbarView` 会将点击劫持给 `com.apple.windowmanager.dragserver` 导致顶栏点击失效/假死），也**严禁在 `updateNSView` 中无条件调用 `window.layoutIfNeeded()`**。
    - `SeamlessTitlebarBridge` 在窗口模式下将 `UnifiedWorkspaceTitlebarRow`（与 `MainWorkspaceView` 共用同一 `WorkspaceColumnMetrics.compute` 精确区间公式，零偏移同步 3 栏宽度）宿主在单个全宽无框 `NSToolbarItem`（`isBordered = false`、`minX = 92`、`width = windowWidth - 104`、`height = 38` 居中于 `midY = 26`）内：保留 macOS 26 原生 `52pt` 红绿灯定位（`closeX=19, closeMidY=26`）、无 Liquid Glass 胶囊、100% 直达 `NSHostingView` 命中测试（`[🔍 ◫]`、折叠 `[◫]`、右栏文件头/浏览器地址栏 `TextField`、`[📝 ◫ 🌐 >_]`），空白区域由背板 `WindowDragBackground` 负责拖拽窗口；进入全屏时自动置 `window.toolbar = nil` 消除灰色顶条并由 `MainWorkspaceView` 原位渲染同一 `UnifiedWorkspaceTitlebarRow(barStartX: 0)`（左侧栏展开 `[🔍 搜索对话… ⌘K]  [◫]`），退出全屏后精确回挂工具栏。
    - **侧边栏纯 SwiftUI 120Hz 阻尼拖拽、丝滑收起展开与右侧整体微惯性居中（`Components/SidebarMotionController.swift`）**：
      - **严禁直接操纵 SwiftUI `NavigationSplitView` 底层 `NSSplitViewController`（会导致 macOS 26 `-[NSSplitViewController _collapse:splitViewItem:animated:]` AutoLayout 约束崩溃）**；主布局改由 `GeometryReader` 精确宽度预算（`sidebarW + dividerCount + centerW + rightW == totalWidth`）+ 纯 SwiftUI `HStack(spacing: 0)` + 原生 `NSVisualEffectView(.sidebar)` 透底材质（`SidebarMaterialBackground`）+ 独立 `1px` 分割线居中叠加 `9pt` 透明拖拽条 `SidebarResizeHandle`（距 `[◫]` 留有安全间隙绝不遮挡按钮点击）。
      - `SidebarMotionController` 在拖拽时以 120Hz 轻微指数阻尼追随指针（`alpha = 0.24`，`220...320pt`；向左拖过 `220pt` 产生弹性阻力并在越界后自动收起），全部收起（`244 -> 0`）与全部展开（`0 -> 244`）均使用 120Hz 利落临界阻尼二阶弹簧（`stiffness: 260, damping: 32`，~`0.28s`）平滑过渡，静止自动停表 0% CPU 占用；侧栏收起态在窗口模式自动平滑避让红绿灯（`84pt`），全屏模式贴合左缘（`16pt`）。
      - `CenterInertiaState` 采用**单一克制惯性通道**（吸收 `0.45x` 位移、`stiffness: 290, damping: 34`，~`0.24s` 快速回中）整体作用于 `ChatView` 内容区，确保章鱼 Logo、标题、工作区标签与输入框始终严格锁定对齐、作为右侧整体轻快自然地过渡居中。
  - **双模式多项目 + 独立对话左侧栏（Liquid Glass + 统一 18px 左对齐栅格）**：
    - 顶栏右侧统一并排放置无框 **`🔍` 搜索对话（`⌘K`）** 与 **`◫` 隐藏/显示边栏**（无冗余品牌 Logo/Title）；主导航紧贴顶部且严格仅保留 **`新建对话`** 与 **`自动化`**。
    - **可折叠 `项目` 分区**：折叠态常显 `>`，展开态默认隐藏箭头、鼠标悬停分区标题行时平滑浮现 `⌄`（单 `chevron.right` `0°`/`90°` 旋转）；右侧操作按钮采用「**创建新项目**（`folder.badge.plus`，与新建对话 `+` 明确区分）」+「自定义边栏（`slider.horizontal.3`）」，平时隐藏、悬停分区标题行时平滑浮现（启用非默认筛选时自定义图标常显），且分区标题行固定高度 `26pt`：
      - **Antigravity 文件夹样式（默认）**：项目行无多余箭头，点击含对话项目时通过 `AnimatedFolderIcon` 弹簧动画开合文件夹；**0 对话项目保持闭合文件夹图标且点击直接切换至该工作区草稿**，同时在「自定义边栏」提供「隐藏无对话项目」筛选（全部隐藏时显示一行快速恢复按钮）；支持多目录工作区。
      - **OpenCode 项目图标样式**：自动探测项目本地图标（`ProjectLogoDiscoverer`）或渲染首字母徽章，并在子对话左侧绘制 1px 竖向引导线。
      - **拖拽隔离与对话移动（`SidebarProjectRowView.swift`、`SidebarConversationRowView.swift`）**：项目行与对话行均采用严格固定高度 **`30pt`**（`.frame(height: 30)`），确保悬停切出快捷按钮时零上下跳动；项目 `.onDrag` 严格绑定于项目标题行（160ms 防抖延迟 + 弹簧过渡），对话行拥有独立 `.onDrag`（支持将单条对话跨项目或拖至独立「对话」分区并持久化至 SQLite，绝不连带拖拽整个项目）；同时支持从 Finder 拖入文件夹。
      - **紧凑选中高亮与悬停快捷操作**：对话缩进置于选中高亮胶囊外侧（无过宽左前缀）；侧边栏所有行与快捷按钮统一采用 `HarnessNoPressFeedbackButtonStyle`（消除 macOS `.plain` 按钮按压时的文字颜色闪烁渐变）；项目行、对话行（`30pt` 高度）与分区标题栏统一采用 `22×22` 圆形快捷按钮（行内上/下/右严格等距 `4pt` 内边距且整条边栏右侧按钮统一垂直对齐），打开原生 `NSMenu` 时保持操作区与 `⋮` 按钮高亮并在菜单关闭后清理悬停态；双击对话或点击菜单「重命名」通过 `Components/InlineRenameTextField.swift`（原生无框 `NSTextField`，支持全选、中文 IME 组合输入、回车/失焦提交、`Esc` 取消，编辑态移除 `.onDrag`）直接在原处编辑对话标题；悬停对话显示「归档」与「`⋮` 更多」（重命名、固定对话/项目、`复制 >` 子菜单、归档、删除）；悬停项目显示「`⋮` 更多」（固定项目、复制名称/路径、重命名、项目设置、在「访达」中显示、删除项目）与「`+` 新建对话」；支持自定义边栏切换「显示已归档对话」。
    - **可折叠 `对话` 分区（Antigravity 独立对话）**：与 `项目` 分区行为完全一致（固定高度 `26pt`、折叠态常显 `>`、展开态悬停显示 `⌄`、右侧 `+` 新建独立对话按钮平时隐藏并在悬停标题行时平滑浮现），无冗余占位说明文字，运行于应用隔离虚拟目录（`~/Library/Application Support/TietiezhiHarness/ScratchWorkspace`）；**当独立对话数为 0 且未处于独立对话态/未拖拽对话时自动隐藏整个分区**，避免悬空标题行，并可在「自定义边栏」一键「新建独立对话」。
    - 底部为**通透整行**全宽 `设置` 入口（移除旧版 `● Codex CLI` 绿灯状态与分割线）。
  - **Antigravity 风格可大幅拖宽右侧工作区（`Views/RightWorkspacePanelView.swift`、`Views/RightWorkspaceTabBar.swift`、`Views/FileEditorView.swift`、`Components/CodeEditorTextView.swift`、`Models/WorkspaceEditorModels.swift`、`AppViewModel+WorkspaceEditor.swift`）**：
    - 彻底移除 macOS 26 `.inspector`，将 `RightWorkspacePanelView` 作为纯 SwiftUI `HStack` 第三栏挂载；**解除旧版 `720pt`/`440pt` 硬上限**（仅保底中栏 `≥ 280pt`，默认宽面板 `680pt`，支持任意向左大幅拖宽，并提供 `⤢` 一键宽屏展开/还原按钮，窄屏展开时自动收起左侧对话栏）。
    - **顶部统一 Tabs（`RightWorkspaceTabBar.swift`）**：右侧 `52pt` 顶栏直接承载全部打开的文件标签与可切换的 `🌐 浏览器` 标签，并附 `+` 菜单（打开浏览器、切换终端、显示目录树、添加工作区文件夹）、`⤢` 宽屏按钮、目录树开关及最右侧 `[📝  ◫  🌐  >_]`；浏览器地址栏下沉至 `BrowserView` 内 `53pt` 下方获得全宽展示空间。
    - **直接编辑 + 行号 + 划选「引用 / 评论」直插对话**：`CodeEditorTextView` 内置 `CodeEditorLineNumberRulerView`（`42pt` 等宽行号与批注薄荷绿侧标），支持直接编辑、`⌘S` 保存与磁盘重新加载（`↻`）；划选代码后自动在选区旁浮现「引用」「评论」条（右键菜单同步支持），**引用与评论均直接以 `@相对路径#L起-L止` + 代码块格式插入当前对话输入框**，评论同时沉淀在文件批注列表中可随时查看、重插或删除。
    - **反向布局 + 可拖拽目录树与筛选**：打开文件后左侧展示编辑器、最右侧目录树拥有独立 `9pt` 拖拽边界（`150...400pt`，默认 `216pt`）、顶部「工作区」+ 刷新按钮 + `筛选文件…` 递归实时检索，并采用内置 MIT 协议的 VS Code `material-icon-theme` SVG 目录图标集（`Resources/MaterialFolderIcons/`，原生 `_NSSVGImageRep` 矢量渲染；单色边栏装饰图标继续保持极简轮廓）。

## 2. 关键视图与组件

- **`Views/ChatView.swift`、`Views/ChatMessageTimelineView.swift`、`Views/ChatTurnComponents.swift`、`Components/ChatStreamMotion.swift`、`Components/ComposerTextView.swift`、`Components/MarkdownContentView.swift` & `Components/MessageFooterView.swift`**：
  - 空白新对话极简居中展示智能体头像、`今天想构建什么？` 与工作区/独立对话标签；发送首条消息时平滑淡出过渡进入对话流。对话正文流彻底移除冗余的厂商图标与渠道名，由 `ChatTurnBuilder` 按用户提问归组为 `AgentTurnGroup` 并合并 `.assistant` 工具调用与 `.tool` 结果行，支持 4 档工具展开详细程度（`ToolDetailMode`：`详细` / `标准` / `精简` / `极简`，默认 `标准`）。
  - **OpenCode 风格实时贴底与丝滑过渡动效**（核心状态机位于 `TietiezhiHarnessCore/Formatting/ChatAutoScrollMachine.swift` 与 `StreamingTextDripEngine.swift`，120Hz 驱动位于 `Components/ChatStreamMotion.swift`）：
    - **零延迟贴底跟踪（`ChatAutoScrollMachine` + `ChatScrollController`）**：结合 macOS 26 `.defaultScrollAnchor(isFollowing ? .bottom : .top, for: .sizeChanges)`、`.scrollPosition($scrollPosition)`、`.onScrollGeometryChange` 与 `.onScrollPhaseChange`，严格区分内容增长与用户主动上滑（带 in-flight pin 保护与 300ms 收尾 `.settling` 尾段），实时锁底绝不抢夺用户滚动；上滑离开底部超过 `140pt` 后在输入框上方居中浮现「回到底部」圆形按钮（配 20pt 底部羽化渐隐）。
    - **120Hz 因果自适应流式节流与墨水渐显（`AdaptiveTextDrip` + `StreamingMarkdownSanitizer` + `StreamingTextRevealController`）**：采用 OpenCode 漏桶速度控制器平滑 32ms–150ms SSE 突发批次、90ms 线性排空收尾，支持英文按词/中文逐字边界对齐、屏蔽悬挂块前缀（`###`/`-`/`1.`/```` ``` ````）与半截表格行、动态闭合悬挂行内语法，并在尾段字符前沿施加 220ms 柔和墨水淡入（静止自动停表 0% CPU）；思考/工具执行态配备单色 `ShimmerLabel` 扫光。
    - **发送消息入场与零闪烁原子交接（`UserMessageArrivalModifier` + `AppViewModel` 原子刷新）**：仅对新发送用户气泡施加 0.32s 临界阻尼弹簧上浮与 OpenCode 曲线柔和表面抬亮（历史对话切换零重播），且在 `.messageFinalized`/`.runCompleted` 先完成 SQLite 读取再于同一主线程节拍原子替换消息并清空流式缓冲，消除流式结束闪白与跳动（完整尊重 `accessibilityReduceMotion`）。
  - 原生零 WebView GFM Markdown 渲染器（核心解析位于 `TietiezhiHarnessCore/Formatting/MarkdownBlockParser.swift`）：支持 `h1`–`h6` 标题、GFM 管道表格（`Grid` 列对齐 + 单元格内联 Markdown + 横向滚动）、复用 `SyntaxHighlighter` 的围栏代码块语法高亮（```` ``` ```` / `~~~`）、嵌套有序/无序/任务勾选列表、多行引用与内联代码徽章。
  - 每条消息下方固定渲染无界限底部记录与操作栏（`MessageFooterView`）：用户消息下方展示时间、复制、Fork；Agent 回复下方统一展示实际回复模型、Token 数量（悬停显示输入/输出/思考/缓存明细）、TPS、耗时、时间、复制与 Fork（调用 `AppViewModel.forkConversation(fromMessageID:)`）。
  - 底部浮动输入框使用原生 AppKit `ComposerTextView`（精确光标对齐、内容未超 `140pt` 零滚动条、默认 `Enter` 直接发送与 `Shift+Enter` 插入标准 `\n` 换行，忽略 CapsLock/小键盘修饰位且兼容中文 IME 选词）；左下角并排集成固定 `15×15` 等宽图标槽的 **`AgentModeSelector`** 与 **`ModelSelectorPopover`**（未添加供应商时显示「选择模型」）；右侧 `TokenUsageMeterView` 弹层去除分割线，采用留白与浅色色块（`subtleSurface`）三列等宽展示会话明细，且上下文水位以 `ConversationCompactor.currentContextTokens` 锚定模型实报 `inputTokens + outputTokens`（涵盖系统提示词、网关技能与工具定义）再叠加后续增量，未获 API 回传时回退至含 `systemPrompt` 的字符估算。
- **`Components/VendorLogoView.swift`、`Components/ModelSelectorPopover.swift` & `Components/AgentModeSelector.swift`**：`ModelSelectorPopover` 采用现代 `NSImage(size:flipped:drawingHandler:)` 渲染高清 16×16 官方 `lobe-icons` 菜单图标，通过 `popUpMenuAboveAnchor` **向上弹出**原生 macOS 26/27 级联菜单并悬停展开思考等级子菜单（配合跨 SDK 安全的 `NSMenuItem.forceImageVisible()` 确保 macOS 27 默认显示图标）；`AgentModeSelector` 同样基于紧凑原生 macOS 27 Liquid Glass `NSMenu`（`showsStateColumn = false`，无勾选列、无分割线与底栏），在 `NSMenuItem.view` 内嵌轻量 AppKit 顶栏管理图标与智能体行，选中的智能体以半透明着色玻璃底色 + `CAGradientLayer` 120Hz 从左到右扫光动画高亮呈现。
- **`Views/TerminalDrawerView.swift` & `Views/BrowserView.swift`**：
  - 底部纯 SwiftUI 终端抽屉（`TerminalResizeHandle` 拖拽调高，非 `VSplitView`）仅在顶边保留 1 条细分割线，标题栏与 `SwiftTerm` `LocalProcessTerminalView` 统一无缝暗色底色；终端选区采用柔和半透明白（`white alpha 0.24`），光标为纯白闪烁竖线（`\u{1B}[5 q`）。
  - 内置浏览器默认打开**零网络内置起始页**（提供 `localhost:3000`/`5173`/`8080` 及常用开发文档一键入口，可在「设置 → 常规」自定义默认主页），不再默认强制加载 GitHub。
- **`Views/SettingsView.swift`、`Views/SettingsGeneralView.swift`、`Views/SettingsNotificationAndMCPViews.swift`、`Views/SettingsProvidersAndAgentsViews.swift` & `Views/SettingsProjectAndSkillsViews.swift`**：
  - 对标 Antigravity 的**大号应用内居中设置弹窗**（最大 `960×680`，点击遮罩、`Esc` 或右上角 `✕` 关闭；左侧固定 `224px` 不可折叠栏 + 顶部微圆角（`8pt`）`🔍 搜索设置`，左右区域仅以色块自然过渡、所有设置页面内部彻底移除分割线；同区域按钮统一采用等高 `30pt` 规范样式；全部 7 个页面共享同一 `SettingsPageTemplate` 模板，标题/单行副标题/右侧按钮像素级对齐且顶部 `24pt` 渐隐滚动）。
  - **偏好设置 + 全局配置 + 项目分层结构**（暂不包含外观与语音）：
    - `偏好设置`：`常规`（自动标题生成与专用「标题生成模型」选择、工具展开详细程度 4 档 `详细` / `标准` / `精简` / `极简` 默认 `标准`、发送快捷键默认 `Enter` 发送 / `Shift+Enter` 换行且可切换 `⌘+Enter`、内置浏览器默认主页）、`通知`（智能体完成通知、提示音与音量滑块、跳转 macOS 系统通知设置）。
    - `全局配置`：`供应商`、`智能体`（内置系统默认全能助手 `Tietiezhi` + Osaurus 5 智能体团队 `Builder`/`Planner`/`Scout`/`Keeper`/`Courier`，配套模块化分层矢量「贴贴纸章鱼小队」捏脸引擎 `OctopusAvatarRecipe`（`octo:v2:`，兼容 `octo:v1:`）+ `OctopusAvatarRenderer` + `AgentAvatarView`，支持 11 个独立维度（配色含 12 预设色板与 macOS 原生 `ColorPicker` 任意 `#RRGGBB` 色盘取色并自动 HSB 派生和谐 8 色板、7 花纹、10 表情、7 脸颊、16 头饰、8 眼镜、8 颈饰、14 左手道具、14 右手道具、7 氛围特效、8 背景徽章）与 10 个精选预设；支持在智能体设置页一键随机或 11 维度实时拼装并持久化至 `agents.avatar_id`；对话选择器文案统一为「智能体」不含「模式」，每个智能体可独立勾选工具集）、`技能`（`~/.tietiezhi/skills/*/SKILL.md`）、`MCP 与工具`（`~/.tietiezhi/mcp.json` + 核心 5 工具 + 网页与研究 + macOS 原生应用工具）。
    - `项目`：列出所有已添加的 `SidebarProject`，点入可管理该项目的工作区目录、项目专属 `.agents/skills/*/SKILL.md` 及项目级工具覆盖开关。

## 3. 定时自动化与 Cron 调度（`CronParser.swift`, `AutomationScheduler.swift`, `AutomationsView.swift`）

- **`CronParser`**：支持 `.interval(seconds:)`、`.daily(hour:minute:)`、`.weekly(weekday:hour:minute:)` 与 5 段标准 `.cron(expression:)`（`*`、`*/n`、`a-b`、`a,b`），严格返回 `> now` 的下一次触发时间；格式非法时抛出具象化 `CronParseError`。
- **`AutomationScheduler`**（`actor`）：防重入锁 `activeJobIDs: Set<UUID>` 与防睡眠积压连发推进；每次触发或 `triggerNow(jobID:)` 创建关联 `Conversation` 与 `AutomationRunLog` 并执行配置提示词、Agent、厂商、模型与思考等级。
