---
name: memory-maintenance
description: 供后续新开会话的 AI Agent 自动维护 AGENTS.md、.agents/skills/ 专题记忆库与执行 check_memory.py 门禁的标准协议。
---

# 目录式记忆自动维护协议

> 所有后续新开窗口的 AI 会话，在完成新需求开发、Bug 修复、文件增删改或架构调整后，**必须**在提交 PR 前执行本协议，确保目录式记忆库始终与真实代码 100% 同步。

## 1. 触发时机（何时必须更新记忆）

只要本次改动涉及以下任一项，即触发记忆更新：
1. 新增、重命名或删除 `Sources/`、`Tests/`、`scripts/`、`.agents/scripts/` 下的文件或模块；
2. 新增或修改核心数据模型、SQLite 表结构、AI 厂商/协议适配、Tool 工具 ID/参数、定时自动化或 UI 主视图交互；
3. 变更构建、测试、打包或 CI/CD 流程与依赖约束；
4. 用户明确提出新的项目规则、红线或架构约定。

## 2. 更新步骤

1. **定位受影响的专题文档**：
   - Target/目录边界、并发规则、构建测试脚本变更 → 更新 `.agents/skills/architecture/SKILL.md`
   - 厂商、模型目录、思考等级映射、凭据发现/Keychain 规则变更 → 更新 `.agents/skills/providers-and-auth/SKILL.md`
   - SQLite Schema、Store、Runner、压缩/标题生成、基准测试变更 → 更新 `.agents/skills/persistence-and-runtime/SKILL.md`
   - 工作区工具、Shell 安全、`EventKit`/通知集成、PTY 终端变更 → 更新 `.agents/skills/tools-and-macos/SKILL.md`
   - SwiftUI 视图、`AppViewModel`、浏览器、设置页、定时调度变更 → 更新 `.agents/skills/ui-workspace-and-automation/SKILL.md`
   - 若新增全新专题领域：新建 `.agents/skills/<topic>/SKILL.md`（必须包含 `name` 与 `description` YAML frontmatter），并在 `AGENTS.md` 的「目录架构」与「专题记忆库索引」中登记。
2. **精简原则（严控 `AGENTS.md` 体积）**：
   - `AGENTS.md` **严格不得超过 `20,480` 字节**（建议保持在 `7,000`–`12,000` 字节）。
   - 详细模块实现、符号名、参数与机制只写入 `.agents/skills/<topic>/SKILL.md`；`AGENTS.md` 仅保留跨会话通用红线、工作流命令、目录概览与专题索引。
3. **验证记忆一致性与代码健康度**：
   在当前 worktree 根目录运行：
   ```bash
   python3 .agents/scripts/check_memory.py
   ```
   若需先确认暂存区涉及的记忆提示，可附带 `--check-staged` 或 `--warn-stale`。

## 3. `check_memory.py` 强制门禁项

该脚本在本地与 GitHub Actions `hygiene` 任务中自动运行，校验以下 5 项硬指标：
1. `AGENTS.md` 存在且大小 `<= 20,480` 字节；
2. `.agents/skills/<topic>/SKILL.md` 均非空、拥有合法 YAML frontmatter（`name` 与 `description`），且已在 `AGENTS.md` 索引中引用；
3. `Sources/TietiezhiHarnessCore/` 与 `Sources/TietiezhiHarness/` 下每个 `.swift` 文件行数 `<= 750` 行；
4. 仓库源码与文档中零硬编码私钥头与真实 API 密钥；
5. `VERSION`（`0.1.<n>`）、`Resources/App/Info.plist` 与 `changelog.json` 版本号严格一致。
