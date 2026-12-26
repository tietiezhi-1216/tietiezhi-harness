# Tietiezhi Harness

<p align="center">
  <img src="assets/icons/tietiezhi-octopus-clean-macos.png" width="160" alt="Tietiezhi Harness Icon" />
</p>

原生 macOS AI Agent Harness（Swift 6 + SwiftUI，macOS 14+），基于 MIT 协议开源。

## 开发与版本规范

- **Git Worktree 单模板隔离开发**（APFS COW 零拷贝，详见 [AGENTS.md](AGENTS.md)）：
  - 通过 `python3 .agents/scripts/worktree.py create <slug>` 从唯一只读模板 `.worktrees/_template` 零拷贝创建任务工作树，构建复用主目录 `.build` 缓存。
  - 每个任务独立 PR（Squash Merge），合入后执行 `python3 .agents/scripts/worktree.py finish <worktree-path>` 自动清理。
- **版本号（`0.1.x` 末位无限递增）**：
  - 单一事实源为根目录 [VERSION](VERSION)，每个 PR 通过 `python3 .agents/scripts/bump_version.py` 自动递增末位并同步 `Resources/App/Info.plist` 与 [changelog.json](changelog.json)。
- **分发与更新（GitHub Releases）**：
  - 通过 `.github/workflows/release.yml` 在 GitHub Actions macOS runner 上构建、可选 Apple Developer ID 签名与公证，并发布至 GitHub Releases（附 `SHA256SUMS.txt`）。

## 图标资产

- 当前应用图标：`Resources/App/AppIcon.icns` 与 `Resources/App/Assets.xcassets/AppIcon.appiconset/`（使用白底清爽版章鱼）
- 源资产与备选：[assets/icons/](assets/icons/)（保留清爽白底版与完整便签白底版两套高清重绘资产）

## 本地构建

```bash
swift build
bash scripts/bundle-app.sh debug
```

## 开源协议

本项目基于 [MIT License](LICENSE) 开源，使用或二次分发时保留原始版权与署名声明即可。
