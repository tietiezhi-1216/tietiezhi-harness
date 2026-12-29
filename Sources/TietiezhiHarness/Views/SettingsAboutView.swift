import AppKit
import SwiftUI
import TietiezhiHarnessCore

@MainActor
private final class AboutPaneUIState: ObservableObject {
    @Published var changelogEntries: [AppChangelogEntry] = []
    @Published var isExpandedAllHistory = false
    @Published var didCopyVersion = false
}

/// About Settings pane (`关于`):
/// - Shows app identity, current version/build, macOS environment, and one-click version copy.
/// - Integrates live GitHub Releases update checks, download progress, and auto-check preference.
/// - Displays bundled `changelog.json` release history and MIT open-source repository links.
struct AboutSettingsPane: View {
    @Bindable var viewModel: AppViewModel

    @StateObject private var ui = AboutPaneUIState()

    private static let repositoryURL = URL(string: "https://github.com/tietiezhi-1216/tietiezhi-harness")!
    private static let releasesURL = URL(string: "https://github.com/tietiezhi-1216/tietiezhi-harness/releases")!
    private static let issuesURL = URL(string: "https://github.com/tietiezhi-1216/tietiezhi-harness/issues")!
    private static let defaultVisibleHistoryCount = 5

    private var architectureLabel: String {
        #if arch(arm64)
        return "arm64"
        #elseif arch(x86_64)
        return "x86_64"
        #else
        return "unknown"
        #endif
    }

    private var macOSVersionLabel: String {
        let v = ProcessInfo.processInfo.operatingSystemVersion
        if v.patchVersion > 0 {
            return "macOS \(v.majorVersion).\(v.minorVersion).\(v.patchVersion)"
        }
        return "macOS \(v.majorVersion).\(v.minorVersion)"
    }

    private var versionCopyText: String {
        let controller = viewModel.updateController
        return "Tietiezhi Harness v\(controller.currentVersion) (Build \(controller.currentBuild)) · \(macOSVersionLabel) · \(architectureLabel)"
    }

    private var visibleEntries: [AppChangelogEntry] {
        if ui.isExpandedAllHistory || ui.changelogEntries.count <= Self.defaultVisibleHistoryCount {
            return ui.changelogEntries
        }
        return Array(ui.changelogEntries.prefix(Self.defaultVisibleHistoryCount))
    }

    var body: some View {
        SettingsPageTemplate(
            title: "关于",
            subtitle: "查看版本信息、检查软件更新与最近变更记录。"
        ) {
            // Section 1: 应用与版本信息
            SettingsFlatRow {
                HStack(alignment: .center, spacing: 14) {
                    AppMascotView(size: 50)

                    VStack(alignment: .leading, spacing: 4) {
                        HStack(spacing: 8) {
                            Text("Tietiezhi Harness")
                                .font(.system(size: 15.5, weight: .semibold))
                            Text("v\(viewModel.updateController.currentVersion)")
                                .font(.system(size: 11.5, weight: .semibold, design: .monospaced))
                                .foregroundStyle(HarnessTheme.mintAccent)
                                .padding(.horizontal, 7)
                                .padding(.vertical, 2)
                                .background(
                                    Capsule(style: .continuous)
                                        .fill(HarnessTheme.mintAccent.opacity(0.14))
                                )
                            Text("Build \(viewModel.updateController.currentBuild)")
                                .font(.system(size: 11, design: .monospaced))
                                .foregroundStyle(.tertiary)
                        }

                        Text("原生 macOS AI Agent Harness · MIT License")
                            .font(.system(size: 12))
                            .foregroundStyle(.secondary)

                        Text("\(macOSVersionLabel) · \(architectureLabel)")
                            .font(.system(size: 11, design: .monospaced))
                            .foregroundStyle(.tertiary)
                    }

                    Spacer(minLength: 8)

                    Button {
                        copyVersionInfo()
                    } label: {
                        HStack(spacing: 5) {
                            Image(systemName: ui.didCopyVersion ? "checkmark" : "doc.on.doc")
                                .font(.system(size: 11, weight: .medium))
                            Text(ui.didCopyVersion ? "已复制" : "复制版本信息")
                        }
                    }
                    .buttonStyle(HarnessSecondaryButtonStyle(compact: true))
                }
            }

            // Section 2: 软件更新
            VStack(alignment: .leading, spacing: 8) {
                Text("软件更新")
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundStyle(.secondary)

                SettingsFlatRow {
                    VStack(alignment: .leading, spacing: 10) {
                        HStack(spacing: 12) {
                            VStack(alignment: .leading, spacing: 3) {
                                HStack(spacing: 6) {
                                    updateStatusIcon
                                    Text(updateHeadline)
                                        .font(.system(size: 13, weight: .medium))
                                }
                                Text(viewModel.updateController.statusSummary)
                                    .font(.system(size: 11.5))
                                    .foregroundStyle(updateStatusColor)
                            }
                            Spacer()
                            updateActionButton
                        }

                        if case .downloading(_, let progress) = viewModel.updateController.phase {
                            ProgressView(value: progress, total: 1.0)
                                .progressViewStyle(.linear)
                                .tint(HarnessTheme.mintAccent)
                        }
                    }
                }

                SettingsFlatRow {
                    HStack(spacing: 12) {
                        VStack(alignment: .leading, spacing: 3) {
                            Text("启动时自动检查更新")
                                .font(.system(size: 13, weight: .medium))
                            Text("静默查询 GitHub Releases 新版本（每 6 小时最多一次），不中断当前工作。")
                                .font(.system(size: 11.5))
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        Toggle("", isOn: Binding(
                            get: { viewModel.generalPreferences.autoCheckForUpdates },
                            set: { val in
                                viewModel.generalPreferences.autoCheckForUpdates = val
                                viewModel.saveGeneralPreferences()
                            }
                        ))
                        .labelsHidden()
                        .toggleStyle(.switch)
                        .tint(HarnessTheme.mintAccent)
                        .controlSize(.small)
                    }
                }
            }

            // Section 3: 最近更新记录
            VStack(alignment: .leading, spacing: 8) {
                HStack(alignment: .center) {
                    Text("最近更新记录")
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundStyle(.secondary)
                    Spacer()
                    if ui.changelogEntries.count > Self.defaultVisibleHistoryCount {
                        Button(ui.isExpandedAllHistory ? "收起" : "展开全部 (\(ui.changelogEntries.count))") {
                            ui.isExpandedAllHistory.toggle()
                        }
                        .buttonStyle(HarnessGhostButtonStyle())
                    }
                }

                if visibleEntries.isEmpty {
                    SettingsFlatRow {
                        HStack(spacing: 12) {
                            Text("暂未读取到本地更新记录，可前往 GitHub Releases 查看完整版本历史。")
                                .font(.system(size: 12))
                                .foregroundStyle(.secondary)
                            Spacer()
                            Button("查看 Releases") {
                                NSWorkspace.shared.open(Self.releasesURL)
                            }
                            .buttonStyle(HarnessSecondaryButtonStyle(compact: true))
                        }
                    }
                } else {
                    ForEach(visibleEntries) { entry in
                        changelogEntryRow(entry)
                    }
                }
            }

            // Section 4: 开源与链接
            VStack(alignment: .leading, spacing: 8) {
                Text("开源与链接")
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundStyle(.secondary)

                SettingsFlatRow {
                    HStack(spacing: 10) {
                        Button {
                            NSWorkspace.shared.open(Self.repositoryURL)
                        } label: {
                            Label("GitHub 仓库", systemImage: "chevron.left.forwardslash.chevron.right")
                        }
                        .buttonStyle(HarnessSecondaryButtonStyle(compact: true))

                        Button {
                            NSWorkspace.shared.open(Self.releasesURL)
                        } label: {
                            Label("Releases 发布页", systemImage: "arrow.down.circle")
                        }
                        .buttonStyle(HarnessSecondaryButtonStyle(compact: true))

                        Button {
                            NSWorkspace.shared.open(Self.issuesURL)
                        } label: {
                            Label("反馈问题", systemImage: "exclamationmark.bubble")
                        }
                        .buttonStyle(HarnessSecondaryButtonStyle(compact: true))

                        Spacer()
                    }
                }

                Text("基于 MIT License 开源 · 贴贴纸（Tietiezhi Harness）")
                    .font(.system(size: 11))
                    .foregroundStyle(.tertiary)
                    .padding(.horizontal, 4)
            }
        }
        .onAppear {
            if ui.changelogEntries.isEmpty {
                ui.changelogEntries = AppChangelogLoader.loadBundledEntries()
            }
        }
    }

    private func changelogEntryRow(_ entry: AppChangelogEntry) -> some View {
        SettingsFlatRow {
            VStack(alignment: .leading, spacing: 7) {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text("v\(entry.version)")
                        .font(.system(size: 11.5, weight: .semibold, design: .monospaced))
                        .foregroundStyle(
                            entry.version == viewModel.updateController.currentVersion
                                ? HarnessTheme.mintAccent
                                : HarnessTheme.primaryText
                        )
                    Text(entry.title)
                        .font(.system(size: 12.5, weight: .medium))
                        .lineLimit(1)
                        .truncationMode(.tail)
                    Spacer(minLength: 8)
                    Text(entry.formattedDate)
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundStyle(.tertiary)
                }

                ForEach(Array(entry.categories.enumerated()), id: \.offset) { _, category in
                    VStack(alignment: .leading, spacing: 3) {
                        ForEach(Array(category.items.enumerated()), id: \.offset) { _, item in
                            HStack(alignment: .top, spacing: 6) {
                                Text(category.label)
                                    .font(.system(size: 10.5, weight: .medium))
                                    .foregroundStyle(.secondary)
                                    .padding(.horizontal, 5)
                                    .padding(.vertical, 1)
                                    .background(
                                        RoundedRectangle(cornerRadius: 4, style: .continuous)
                                            .fill(HarnessTheme.canvasBackground.opacity(0.75))
                                    )
                                Text(item)
                                    .font(.system(size: 11.5))
                                    .foregroundStyle(.secondary)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        }
                    }
                }
            }
        }
    }

    private var updateHeadline: String {
        switch viewModel.updateController.phase {
        case .available(let release):
            return "发现新版本 v\(release.version)"
        case .downloading(let release, _):
            return "正在下载 v\(release.version)"
        case .verifying(let release):
            return "正在校验 v\(release.version)"
        case .readyToInstall(let release, _):
            return "v\(release.version) 已准备就绪"
        case .installing(let release):
            return "正在安装 v\(release.version)"
        case .upToDate:
            return "当前已是最新版本"
        case .failed:
            return "检查更新失败"
        default:
            return "检查软件更新"
        }
    }

    @ViewBuilder
    private var updateStatusIcon: some View {
        switch viewModel.updateController.phase {
        case .available, .readyToInstall:
            Image(systemName: "arrow.down.circle.fill")
                .font(.system(size: 13))
                .foregroundStyle(HarnessTheme.mintAccent)
        case .upToDate:
            Image(systemName: "checkmark.circle.fill")
                .font(.system(size: 13))
                .foregroundStyle(HarnessTheme.statusSuccess)
        case .failed:
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.system(size: 13))
                .foregroundStyle(HarnessTheme.statusDanger)
        default:
            EmptyView()
        }
    }

    private var updateStatusColor: Color {
        switch viewModel.updateController.phase {
        case .available, .readyToInstall:
            return HarnessTheme.mintAccent
        case .failed:
            return HarnessTheme.statusDanger
        default:
            return .secondary
        }
    }

    @ViewBuilder
    private var updateActionButton: some View {
        let controller = viewModel.updateController
        switch controller.phase {
        case .checking:
            HStack(spacing: 6) {
                ProgressView()
                    .controlSize(.small)
                Text("检查中…")
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
            }
        case .available, .downloading, .verifying, .readyToInstall, .installing:
            Button("查看更新") {
                controller.presentUpdateSheet()
            }
            .buttonStyle(HarnessPrimaryButtonStyle(compact: true))
        case .failed:
            Button("重试检查") {
                Task { await controller.checkForUpdates(userInitiated: true) }
            }
            .buttonStyle(HarnessSecondaryButtonStyle(compact: true))
        default:
            Button("检查更新") {
                Task { await controller.checkForUpdates(userInitiated: true) }
            }
            .buttonStyle(HarnessSecondaryButtonStyle(compact: true))
        }
    }

    private func copyVersionInfo() {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(versionCopyText, forType: .string)
        ui.didCopyVersion = true
        Task { @MainActor [weak ui] in
            try? await Task.sleep(for: .seconds(1.8))
            ui?.didCopyVersion = false
        }
    }
}
