---
name: tools-and-macos
description: ToolRegistry 无权限拦截执行、精简工作区与 Shell 工具安全实现、EventKit/UserNotifications 原生协议抽象与 PTYSession 终端架构。
---

# 工具集、macOS 原生集成与 PTY 终端规范

## 1. 零权限拦截执行原则（`ToolRegistry.swift`）

- **PyHarness 风格无审批弹窗**：`ToolRegistry.execute` 校验工具同时满足 `agent.enabledToolIDs.contains(toolID)` 与全局 `ToolSettingItem.isEnabled` 后**立即执行**，绝不弹出确认窗口或中断等待用户审批。
- 支持通过 `ToolSettingItem.parameters` 在设置中自定义各工具运行参数，由 `ToolExecutionContext` 注入。

## 2. 精简核心工具集（`WorkspaceTools.swift`）

统一采用 Osaurus 风格 `domain_action` 命名，共 5 个核心工作区/系统工具（`ToolSettingItem.v1CoreToolIDs`）：
1. `file_read`：传入文件路径时支持 `start_line` / `end_line`，受 `maxReadBytes`（默认 `262144`）限制并自动拒绝二进制文件；传入目录路径（或留空默认工作区根目录）时列出目录树，默认跳过 `.git`、`.build`、`node_modules`、`.worktrees`，支持 `max_depth`（1...6）与 `include_hidden`。
2. `file_write`：自动创建父目录并原子写入 UTF-8 文本。
3. `file_edit`：局部精确替换，支持单次 `old_text`/`new_text` + `replace_all`，以及通过 `edits` 数组原子批量执行多处替换（任一替换失败则整文件不写入）。
4. `file_search`：支持关键字大小写不敏感检索或 `is_regex`，受 `maxResults`（默认 100）限制。
5. `shell_run`：非交互执行 `/bin/zsh -c`。
   - **并发与进程组安全**：使用 `posix_spawn` + `POSIX_SPAWN_SETPGROUP` 创建独立进程组，`stdin` 重定向 `/dev/null`，通过 `DispatchSourceRead` + `DispatchSourceProcess` + `DispatchSourceTimer`（超时 `shellTimeoutSeconds`，默认 30s）异步等待退出。超时或任务取消时执行 `killpg(..., SIGKILL)` 清理整组子进程；**禁止**在 Swift 协作线程池调用阻塞的 `Process.waitUntilExit()`。

## 3. macOS 原生系统与 Osaurus 扩展工具（`MacOSNativeTools.swift`, `OsaurusExtendedTools.swift`）

对齐 `osaurus-ai/osaurus`（小恐龙 macOS 原生 Harness）官方命名，内置 5 个分工明确的预设智能体（`Builder`、`Planner`、`Scout`、`Keeper`、`Courier`，各自配置独立 `enabledToolIDs` 子集）与共 **17 个全统一 `domain_action` 工具**（5 核心工作区/Shell + 2 网页与研究 + 10 macOS 原生应用）：

- **Osaurus 网页与原生应用扩展（`OsaurusExtendedTools.swift`，共 7 个工具）**：
  - 网页与研究：`web_fetch`（抓取 HTTP/HTTPS 正文或 JSON）、`web_search`（在线检索并解析标题与来源链接）。
  - Apple Notes / Mail：`notes_list`、`notes_search`、`notes_create`、`mail_list_unread`、`mail_draft`（通过带超时保护的异步 `osascript` 调用，邮件仅创建草稿不自动发送）。
- **EventKit / UserNotifications 协议与测试替身（`MacOSNativeTools.swift`，共 5 个工具）**：
  - `CalendarServiceProtocol`：`EventKitCalendarService`（生产） / `MockCalendarService`（测试）→ `calendar_list`、`calendar_create`（参数 `defaultCalendarName`）
  - `ReminderServiceProtocol`：`EventKitReminderService`（生产） / `MockReminderService`（测试）→ `reminders_list`、`reminders_create`（参数 `defaultReminderList`）
  - `NotificationServiceProtocol`：`UserNotificationService`（生产） / `MockNotificationService`（测试）→ `notification_schedule`
- **Swift 6 与 TCC 安全约束**：
  - 非 `Sendable` 的 `EKEventStore`、`EKEvent`、`EKReminder` 严格封装在 `actor` 内，仅对外返回 `Sendable` DTO（`CalendarEventDTO`、`ReminderItemDTO`、`NotificationScheduleResult`）。
  - **延迟 TCC 请求**：应用启动与自动化测试绝不主动请求日历/提醒权限，仅在真实工具被调用或用户点击设置页检测按钮时才向系统申请。
  - **未打包进程防护**：`UserNotificationService` 在调用 `UNUserNotificationCenter.current()` 前必须检查 `Bundle.main.bundleURL.pathExtension.lowercased() == "app"`；若在 `swift test` 或命令行二进制下运行，安全降级返回记录结果而不触发未捕获异常。
  - `Resources/App/Info.plist` 必须保留 `NSCalendarsFullAccessUsageDescription`、`NSCalendarsUsageDescription`、`NSRemindersFullAccessUsageDescription`、`NSRemindersUsageDescription`。

## 4. 嵌入式真实交互终端（`SwiftTerm` + `PTYSession.swift`）

- **桌面 UI 交互终端（`Views/TerminalDrawerView.swift`）**：基于 `SwiftTerm` `LocalProcessTerminalView`（`NSViewRepresentable`），在 `workspacePath` 直接拉起交互式 `/bin/zsh -l`（`TERM=xterm-256color`，`COLORTERM=truecolor`）。支持完整 VT100/xterm 仿真、直接点击聚焦键入命令、Tab 补全、方向键历史、Ctrl+C、`vim`/`htop` 等 TUI 应用，**彻底移除**旧版独立文本框按 Return 发送的伪终端交互。
- **Core 层可测试 PTY 引擎（`PTYSession.swift`, `ANSITextParser.swift`）**：保留纯 Darwin `openpty` + `posix_spawn` + `POSIX_SPAWN_SETSID` 实现供无头自动化与单元测试复用。
  - **关键 FD 不变式**：`posix_spawn` 返回后父进程**立即关闭 `slaveFD`**，确保子进程退出时 `masterFD` 能够正常收到 EOF 而不会永久挂起。
  - 输出经 `ANSITextParser` 解析 SGR 颜色、加粗、清行/清屏（`\x1b[2J`）及 `\r` 覆盖写，并严格限制滚动缓冲区（默认最多 `4,000` 行 / `50,000` 字符）。
