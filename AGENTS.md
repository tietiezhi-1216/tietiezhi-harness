# Tietiezhi Harness 项目说明

> 本文件只保留**每次对话必须生效的核心红线与索引**（严格控制在 **20 KB / 20,480 字节以内**，由 CI 强制门禁校验）。长篇设计规范、架构手册与子模块约定后续按专题拆至 `.agents/skills/`，按需加载。

## 核心红线（始终遵守）

- **开源与安全边界**：本仓库为开源项目（MIT License），**严禁**将任何私钥、Apple 签名证书、API Key、个人凭据或内部隐私信息写入源码、文档、提交记录或日志。
- **不要乱备份**：无明确要求不创建 `.bak`、副本、截图、导出文件或临时产物；改文件直接改，回退靠 git。
- **脚本归类**：`scripts/` 只放人工构建/打包运维脚本（如 `bundle-app.sh`）；Agent 工具脚本统一放 `.agents/scripts/`（Python，如 `worktree.py`、`bump_version.py`）。
- **Git Worktree 与 PR 工作流**（每次改动都执行；同对话下次动工也必须新建独立 worktree，严禁直接在主目录 `main` 改代码；纯只读问答不建）：
  1. `python3 .agents/scripts/worktree.py create <slug>`（基于唯一只读模板 `.worktrees/_template` 做 APFS COW 零拷贝克隆，节省磁盘空间；**严禁手动修改 `.worktrees/_template`**，也禁止在 worktree 内 `git checkout` / `git switch` 切换分支）。
  2. SwiftPM 构建默认复用主目录编译缓存：`swift build --scratch-path <主目录>/.build`（`worktree.py create` 会打印 `SWIFT_SCRATCH_PATH`），避免每个任务工作树重复占用 `.build` 空间。
  3. 提交 PR 前递增版本号与更新公告（见下方版本号规范），并完成本地校验：
     - `swift build --scratch-path <主目录>/.build`
     - `bash -n scripts/bundle-app.sh`
     - `python3 -m py_compile .agents/scripts/worktree.py .agents/scripts/bump_version.py`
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

## 常用命令

```bash
# Worktree 生命周期（APFS COW 单模板零拷贝）
python3 .agents/scripts/worktree.py status
python3 .agents/scripts/worktree.py create <slug>
python3 .agents/scripts/worktree.py finish .worktrees/<folder>
python3 .agents/scripts/worktree.py sync-template

# 版本递增与变更日志
python3 .agents/scripts/bump_version.py --pr <PR号> --title "<标题>" --category <新增|优化|修复|文档|变更> --item "<变更说明>"

# 构建与打包
swift build
bash scripts/bundle-app.sh debug
```

## 目录架构

```text
tietiezhi-harness/
├── .github/workflows/
│   ├── ci.yml                  CI 门禁（macOS Swift 编译/打包、脚本与文档规范、版本一致性校验）
│   └── release.yml             GitHub Release 发版流水线（Tag v0.1.* 触发，支持可选 Apple 签名公证）
├── .agents/
│   ├── scripts/                Agent 自动化工具（worktree.py、bump_version.py）
│   └── skills/                 专题记忆库（按需渐进加载）
├── Sources/TietiezhiHarness/   原生 macOS SwiftUI 应用入口
├── Resources/App/              Info.plist、AppIcon.icns、Assets.xcassets
├── assets/icons/               品牌图标源资产（保留清爽白底与完整便签白底两套）
├── scripts/                    人工构建与打包脚本（bundle-app.sh）
├── VERSION                     版本号单一事实源（0.1.x）
├── changelog.json              PR 级更新公告（保留最近 100 条）
└── LICENSE                     MIT License（仅需保留署名权）
```

## 专题记忆库索引（`.agents/skills/`）

当前为空骨架阶段，后续模块落地后按专题沉淀至 `.agents/skills/<topic>/SKILL.md` 并在此登记。
