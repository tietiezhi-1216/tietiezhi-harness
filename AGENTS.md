# Tietiezhi Harness 项目说明

> 本文件只保留**每次对话必须生效的核心红线与索引**（严格控制在 **20 KB / 20,480 字节以内**，由 CI 强制门禁校验）。长篇设计规范、架构手册与子模块约定已拆至 `.agents/skills/`，按需加载。

## 核心红线（始终遵守）

- **开源与安全边界**：本仓库为开源项目（MIT License），**严禁**将任何私钥、Apple 签名证书、API Key、个人凭据或内部隐私信息写入源码、文档、提交记录或日志。
- **纯苹果原生架构**：使用 Swift 6 / SwiftUI 与 Apple 系统框架（`SQLite3`、`URLSession`、`WebKit`、`EventKit`、`UserNotifications`、Darwin `openpty`），**禁止**引入 Node.js / Electron 运行时或非必要第三方包；工具执行遵循无权限审批弹窗设计（PyHarness 风格），`EventKit` / `UserNotifications` 仅在真实调用工具时按需授权。
- **不要乱备份**：无明确要求不创建 `.bak`、副本、截图、导出文件或临时产物；改文件直接改，回退靠 git。
- **脚本归类**：`scripts/` 只放人工构建/测试/打包脚本（`bundle-app.sh`、`test.sh`）；Agent 工具脚本统一放 `.agents/scripts/`（Python：`worktree.py`、`bump_version.py`、`check_memory.py`）。
- **模块化与单文件行数红线**：Swift 源码按职责拆分为独立模块文件，建议单文件 `<= 550` 行，**硬上限 `750` 行**（由 `check_memory.py` 强制检查）。
- **Git Worktree 与 PR 工作流**（每次改动都执行；同对话下次动工也必须新建独立 worktree，严禁直接在主目录 `main` 改代码；纯只读问答不建）：
  1. `python3 .agents/scripts/worktree.py create <slug>`（基于唯一只读模板 `.worktrees/_template` 做 APFS COW 零拷贝克隆，节省磁盘空间；**严禁手动修改 `.worktrees/_template`**，也禁止在 worktree 内 `git checkout` / `git switch` 切换分支）。
  2. SwiftPM 构建默认复用主目录编译缓存：`swift build --scratch-path <主目录>/.build`（`worktree.py create` 会打印 `SWIFT_SCRATCH_PATH`），避免每个任务工作树重复占用 `.build` 空间。
  3. 提交 PR 前递增版本号与更新公告（见下方版本号规范），更新受影响的 `.agents/skills/` 记忆文档，并完成本地全量校验：
     - `swift build --scratch-path <主目录>/.build`
     - `SWIFT_SCRATCH_PATH=<主目录>/.build bash scripts/test.sh`
     - `SWIFT_SCRATCH_PATH=<主目录>/.build bash scripts/bundle-app.sh debug`
     - `bash -n scripts/bundle-app.sh scripts/test.sh`
     - `python3 -m py_compile .agents/scripts/worktree.py .agents/scripts/bump_version.py .agents/scripts/check_memory.py`
     - `python3 .agents/scripts/check_memory.py`
     - `plutil -lint Resources/App/Info.plist`
     - `test "$(wc -c < AGENTS.md)" -le 20480`
  4. 精确提交推送 → `gh pr create --base main` → 待 CI 通过后 `gh pr merge --squash --delete-branch`。**禁止直推 `main` 或强推**。
  5. 合并后必须运行 `python3 .agents/scripts/worktree.py finish <worktree-path>` 回收工作树、删分支并快进主目录 `main`（**严禁 `rm -rf` 删树**）。
- **版本号与更新公告规范（`0.1.x` 末位无限递增）**：
  - 唯一版本源为根目录 `VERSION`（固定 `0.1.<n>`，当前阶段不升 `0.2` / `1.0`，末位随 PR 无限递增），并与 `Resources/App/Info.plist`（`CFBundleShortVersionString` 同步为 `0.1.<n>`、`CFBundleVersion` 严格单调递增纯整数）及 `changelog.json` 保持同步。
  - **每个功能/修复 PR 递增末位一次**：提交 PR 前（或创建 PR 拿到 PR 号后）运行：
    `python3 .agents/scripts/bump_version.py --pr <PR号> --title "<简短标题>" --category <新增|优化|修复|文档|变更> --item "<说明>"`
    该脚本自动更新 `VERSION`、`Resources/App/Info.plist` 与 `changelog.json`（保留最近 100 条）。
- **发布与更新路线（GitHub Releases）**：
  - 所有分发与客户端自动更新统一走 **GitHub Releases**（`.github/workflows/release.yml`）。
  - 推送与 `VERSION` 一致的标签 `v0.1.<n>` 时，由 GitHub Actions `macos` runner 构建 `Tietiezhi Harness.app`、打包 `Tietiezhi-Harness-v0.1.<n>-macOS-arm64.zip` 与 `SHA256SUMS.txt` 并发布 Release。
  - 签名与公证在 GitHub CI/CD 完成：未配置 Apple Developer ID Secrets 时自动回退临时签名（`-`）；配置 `BUILD_CERTIFICATE_BASE64` / `BUILD_CERTIFICATE_PASSWORD` / `APPLE_ID` / `APPLE_APP_SPECIFIC_PASSWORD` / `APPLE_TEAM_ID` 后自动启用 Developer ID 签名与 Apple 公证（Notarization）。
  - 除非用户明确要求发版，**禁止**擅自打 Tag 或发布 GitHub Release。

## 目录式记忆自动维护规则

> **每次新开 AI 会话强制执行**：代码与需求演进必须同步沉淀进仓库记忆库，避免上下文断层与文档腐化。

1. **何时必须更新**：每当出现以下任一变动时，**必须**在同一次 PR 中同步更新对应的 `.agents/skills/<topic>/SKILL.md`：
   - 新增、修改、重命名或删除 `Sources/`、`Tests/`、`scripts/`、`.agents/scripts/` 文件；
   - 新增或变更需求、数据模型、SQLite Schema、AI 厂商/思考等级/凭据规则、工具参数、定时自动化或 UI 交互；
   - 调整构建、测试、打包、CI 门禁或安全规范。
2. **如何更新**：
   - 详细模块设计、关键类型与机制增量写入对应的 `.agents/skills/<topic>/SKILL.md`，**不要把长篇细节塞进 `AGENTS.md`**；
   - 若新增独立专题目录 `.agents/skills/<new-topic>/SKILL.md`（须含 `name` 与 `description` YAML frontmatter），必须同步在本文件「目录架构」与「专题记忆库索引」中登记；
   - 提交前必须执行 `python3 .agents/scripts/check_memory.py`（可用 `--check-staged` 辅助检查暂存变更），确保 `AGENTS.md <= 20,480` 字节、索引完整、Swift 单文件 `<= 750` 行、无明文密钥且版本一致。详细流程见 `.agents/skills/memory-maintenance/SKILL.md`。

## 常用命令

```bash
# Worktree 生命周期（APFS COW 单模板零拷贝）
python3 .agents/scripts/worktree.py status
python3 .agents/scripts/worktree.py create <slug>
python3 .agents/scripts/worktree.py finish .worktrees/<folder>
python3 .agents/scripts/worktree.py sync-template

# 版本递增与记忆/仓库健康度校验
python3 .agents/scripts/bump_version.py --pr <PR号> --title "<标题>" --category <新增|优化|修复|文档|变更> --item "<变更说明>"
python3 .agents/scripts/check_memory.py

# 构建、测试（自动适配 macOS CLT 与 Xcode）与打包
swift build --scratch-path <主目录>/.build
SWIFT_SCRATCH_PATH=<主目录>/.build bash scripts/test.sh
SWIFT_SCRATCH_PATH=<主目录>/.build bash scripts/bundle-app.sh debug
```

## 目录架构

```text
tietiezhi-harness/
├── .github/workflows/
│   ├── ci.yml                      CI 门禁（macOS 构建/测试/打包 + Ubuntu 仓库与记忆健康校验）
│   └── release.yml                 GitHub Release 发版流水线（Tag v0.1.* 触发，支持可选 Apple 签名公证）
├── .agents/
│   ├── scripts/
│   │   ├── worktree.py             APFS COW worktree 生命周期管理
│   │   ├── bump_version.py         0.1.x 版本递增与 changelog 同步
│   │   └── check_memory.py         记忆索引、文件行数、密钥与版本一致性门禁
│   └── skills/                     专题记忆库（按需渐进加载）
│       ├── architecture/SKILL.md
│       ├── providers-and-auth/SKILL.md
│       ├── persistence-and-runtime/SKILL.md
│       ├── tools-and-macos/SKILL.md
│       ├── ui-workspace-and-automation/SKILL.md
│       └── memory-maintenance/SKILL.md
├── Sources/
│   ├── TietiezhiHarnessCore/       核心引擎（Models/Persistence/Providers/Runtime/Tools/Terminal/Automation/Diagnostics）
│   └── TietiezhiHarness/           原生 macOS SwiftUI 应用（Views/Components/AppViewModel/App）
├── Tests/
│   └── TietiezhiHarnessTests/      Swift Testing 自动化测试与性能基准套件
├── Resources/App/                  Info.plist（含日历/提醒 TCC 描述）、AppIcon.icns、Assets.xcassets
├── assets/icons/                   品牌图标源资产（保留清爽白底与完整便签白底两套）
├── scripts/
│   ├── bundle-app.sh               打包生成 dist/Tietiezhi Harness.app
│   └── test.sh                     Swift Testing 测试运行脚本（兼容 Xcode 与 CLT）
├── Package.swift                   Swift 6 包定义（零外部依赖，macOS 14+）
├── VERSION                         版本号单一事实源（0.1.x）
├── changelog.json                  PR 级更新公告（保留最近 100 条）
└── LICENSE                         MIT License（仅需保留署名权）
```

## 专题记忆库索引（`.agents/skills/`）

| 专题路径 | 适用场景（按需读取） |
| :--- | :--- |
| `.agents/skills/architecture/SKILL.md` | 模块边界、零外部依赖原则、Swift 6 并发隔离、单文件行数限制与 CLT 测试方式 |
| `.agents/skills/providers-and-auth/SKILL.md` | 13 家 AI 厂商、`ModelCatalog`、`ThinkingLevelMapper`、`WireAdapters` 与 Keychain/CLI 凭据发现安全规则 |
| `.agents/skills/persistence-and-runtime/SKILL.md` | `SQLiteDatabase` WAL 事务、`HarnessStore`、`AgentRunner` 多会话并发、`ConversationCompactor`、`TitleGenerator`、`BenchmarkRunner` |
| `.agents/skills/tools-and-macos/SKILL.md` | `ToolRegistry` 零弹窗执行、工作区与 Shell 工具、`EventKit`/`UserNotifications` 协议抽象、`PTYSession` 终端 |
| `.agents/skills/ui-workspace-and-automation/SKILL.md` | `MainWorkspaceView`、`AppViewModel` 流式缓冲、文件编辑/终端/`WKWebView` 浏览器、设置面板、`CronParser`/`AutomationScheduler` |
| `.agents/skills/memory-maintenance/SKILL.md` | 未来 AI 会话自动更新 `AGENTS.md` / `.agents/skills/` 与运行 `check_memory.py` 的标准操作协议 |
