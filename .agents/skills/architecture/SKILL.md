---
name: architecture
description: Tietiezhi Harness 模块架构、零外部依赖原则、Swift 6 并发隔离、单文件行数红线与 CLT 测试运行说明。
---

# Tietiezhi Harness 模块架构规范

## 1. 纯苹果原生零外部依赖架构

为彻底替代 Node.js CLI + Electron/Webview 方案并保证冷启动速度、低内存占用与 Swift 6 严格并发安全，MVP 采用**零外部 SwiftPM 依赖**，直接基于 macOS 系统框架构建：

- **网络与流式 SSE**：`URLSession.bytes(for:)` + 自研 `SSEEventParser`
- **并发持久化**：系统 `SQLite3`（`-lsqlite3`）开启 WAL 模式
- **内置终端**：Darwin `openpty` + `posix_spawn` + `DispatchSource` + `ANSITextParser`
- **内置浏览器**：原生 `WKWebView`（`WebKit`，零额外安装包体积）
- **macOS 系统集成**：`EventKit`（日历/提醒事项）+ `UserNotifications`（本地通知）
- **UI 与品牌矢量图标**：`SwiftUI` + `AppKit` + `Canvas`/`Shape`

## 2. Target 与目录边界（`Package.swift`）

`swift-tools-version: 6.0`，最低系统版本 `macOS 14.0`（`arm64`）：

1. **`TietiezhiHarnessCore`**（`Sources/TietiezhiHarnessCore/`，链接 `sqlite3`）：
   - `Models/`：`ConversationModels.swift`、`ProviderModels.swift`、`AgentAndToolModels.swift`、`AutomationModels.swift`
   - `Persistence/`：`SQLiteDatabase.swift`、`HarnessStore.swift`
   - `Providers/`：`CredentialStore.swift`、`ModelCatalog.swift`、`ThinkingLevelMapper.swift`、`WireAdapters.swift`、`LLMProviderClient.swift`
   - `Runtime/`：`ConversationCompactor.swift`、`TitleGenerator.swift`、`AgentRunner.swift`
   - `Tools/`：`ToolRegistry.swift`、`WorkspaceTools.swift`、`MacOSNativeTools.swift`
   - `Terminal/`：`ANSITextParser.swift`、`PTYSession.swift`
   - `Automation/`：`CronParser.swift`、`AutomationScheduler.swift`
   - `Diagnostics/`：`BenchmarkRunner.swift`
2. **`TietiezhiHarness`**（`Sources/TietiezhiHarness/`，依赖 `TietiezhiHarnessCore`）：
   - 仅包含 SwiftUI 视图、`AppViewModel`、可复用 UI 组件与桌面窗口入口，**禁止**将数据库 SQL、HTTP 协议拼装或工具执行逻辑写进 View 层。
3. **`TietiezhiHarnessTests`**（`Tests/TietiezhiHarnessTests/`，依赖 `TietiezhiHarnessCore`）：
   - 使用 Swift `Testing` 框架（`import Testing`），全部通过协议替身与临时目录隔离宿主环境。

## 3. Swift 6 并发与单文件拆分红线

- **单文件行数上限**：每个 `.swift` 文件保持单一职责，建议 `<= 550` 行；**硬门禁 `<= 750` 行**，由 `.agents/scripts/check_memory.py` 与 CI 强制校验。新增功能优先拆分为独立模块文件，严禁堆砌超大单文件。
- **Swift 6 并发隔离**：
  - 所有跨并发边界的数据模型严格实现 `Sendable, Codable, Equatable`。
  - 有状态基础设施（`SQLiteDatabase`、`HarnessStore`、`AgentRunner`、`AutomationScheduler`、`EventKitCalendarService`、`EventKitReminderService`、`UserNotificationService`）使用 `actor` 隔离。
  - 非 `Sendable` 的底层句柄（如 `OpaquePointer`、`EKEventStore`、PTY 文件描述符）严禁逃逸出所属 `actor` 或 `NSLock` 保护范围。

## 4. 本地 CLT 与 CI 构建测试约定

- 主目录构建缓存复用：`--scratch-path <主目录>/.build`。
- 若本机 `xcode-select -p` 为 `/Library/Developer/CommandLineTools`（无 `XCTest.framework`），直接使用 `bash scripts/test.sh`，脚本会自动追加 `--disable-xctest --enable-swift-testing -Xswiftc -plugin-path -Xswiftc /Library/Developer/CommandLineTools/usr/lib/swift/host/plugins/testing`。
- 在完整 Xcode 环境（如 GitHub Actions `macos-latest`）下，`bash scripts/test.sh` 会直接调用标准 `swift test`。
