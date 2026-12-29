import AppKit
import SwiftUI
import TietiezhiHarnessCore

/// Borderless Antigravity-style release update dialog showing version diff,
/// rendered Markdown release notes, live download/SHA-256 progress, and atomic relaunch install.
struct AppUpdateSheetView: View {
    @Bindable var controller: AppUpdateController
    @Environment(\.dismiss) private var dismiss

    private var activeRelease: AppReleaseInfo? {
        switch controller.phase {
        case .available(let r),
             .downloading(let r, _),
             .verifying(let r),
             .readyToInstall(let r, _),
             .installing(let r):
            return r
        default:
            return controller.availableRelease
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            if let release = activeRelease {
                headerView(release: release)
                releaseNotesCard(release: release)
                statusBannerIfNeeded(release: release)
                footerActions(release: release)
            } else {
                emptyStateView
            }
        }
        .padding(22)
        .frame(width: 520)
        .background(HarnessTheme.canvasBackground)
    }

    private func headerView(release: AppReleaseInfo) -> some View {
        HStack(alignment: .center, spacing: 14) {
            Image(nsImage: NSApp.applicationIconImage)
                .resizable()
                .interpolation(.high)
                .frame(width: 48, height: 48)
                .clipShape(RoundedRectangle(cornerRadius: 11, style: .continuous))

            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 8) {
                    Text("发现新版本 v\(release.version)")
                        .font(.system(size: 16, weight: .semibold))
                    Text("GitHub Releases")
                        .font(.system(size: 10.5, weight: .medium))
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 2)
                        .background(
                            Capsule(style: .continuous)
                                .fill(HarnessTheme.subtleSurface)
                        )
                }

                HStack(spacing: 8) {
                    Text("当前 v\(controller.currentVersion) → v\(release.version)")
                        .font(.system(size: 12, design: .monospaced))
                        .foregroundStyle(.secondary)
                    if release.archiveSizeBytes > 0 {
                        Text("·")
                            .foregroundStyle(.quaternary)
                        Text(Self.formatByteCount(release.archiveSizeBytes))
                            .font(.system(size: 11.5, design: .monospaced))
                            .foregroundStyle(.tertiary)
                    }
                    if let published = release.publishedAt {
                        Text("·")
                            .foregroundStyle(.quaternary)
                        Text(Self.dateFormatter.string(from: published))
                            .font(.system(size: 11.5))
                            .foregroundStyle(.tertiary)
                    }
                }
            }

            Spacer()
        }
    }

    private func releaseNotesCard(release: AppReleaseInfo) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 8) {
                let notes = release.releaseNotes.trimmingCharacters(in: .whitespacesAndNewlines)
                if notes.isEmpty {
                    Text("此版本未附带详细更新日志，可前往 GitHub Release 页面查看完整变更。")
                        .font(.system(size: 12.5))
                        .foregroundStyle(.secondary)
                } else {
                    MarkdownContentView(markdown: notes)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(14)
        }
        .frame(minHeight: 150, maxHeight: 260)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(HarnessTheme.subtleSurface)
        )
    }

    @ViewBuilder
    private func statusBannerIfNeeded(release: AppReleaseInfo) -> some View {
        switch controller.phase {
        case .downloading(_, let progress):
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text("正在下载 \(release.archiveAssetName)…")
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                    Spacer()
                    Text("\(Int((progress * 100).rounded()))%")
                        .font(.system(size: 11.5, weight: .medium, design: .monospaced))
                        .foregroundStyle(.secondary)
                }
                ProgressView(value: progress, total: 1.0)
                    .progressViewStyle(.linear)
                    .tint(HarnessTheme.mintAccent)
            }
            .padding(12)
            .background(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(HarnessTheme.subtleSurface)
            )

        case .verifying:
            HStack(spacing: 8) {
                ProgressView()
                    .controlSize(.small)
                Text("正在校验 SHA-256 摘要并解压应用包…")
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
                Spacer()
            }
            .padding(12)
            .background(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(HarnessTheme.subtleSurface)
            )

        case .installing:
            HStack(spacing: 8) {
                ProgressView()
                    .controlSize(.small)
                Text("正在替换应用并准备重启…")
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
                Spacer()
            }
            .padding(12)
            .background(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(HarnessTheme.subtleSurface)
            )

        case .readyToInstall:
            HStack(spacing: 8) {
                Image(systemName: "checkmark.seal.fill")
                    .foregroundStyle(HarnessTheme.statusSuccess)
                Text(
                    controller.isRunningFromAppBundle
                        ? "更新包已通过 SHA-256 校验，点击即可替换并重启。"
                        : "更新包已校验并解压（当前为开发态运行，可在 Finder 中查看新应用包）。"
                )
                .font(.system(size: 12))
                .foregroundStyle(.secondary)
                Spacer()
            }
            .padding(12)
            .background(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(HarnessTheme.subtleSurface)
            )

        case .failed(let message):
            HStack(alignment: .top, spacing: 8) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .foregroundStyle(HarnessTheme.statusDanger)
                    .padding(.top, 1)
                Text(message)
                    .font(.system(size: 12))
                    .foregroundStyle(.primary)
                Spacer()
            }
            .padding(12)
            .background(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(HarnessTheme.statusDanger.opacity(0.12))
            )

        default:
            EmptyView()
        }
    }

    private func footerActions(release: AppReleaseInfo) -> some View {
        HStack(spacing: 8) {
            Button("跳过此版本") {
                controller.skipVersion(release.version)
                dismiss()
            }
            .buttonStyle(HarnessGhostButtonStyle())
            .disabled(controller.isBusy)

            Button("Release 页面") {
                controller.openReleasePage(release)
            }
            .buttonStyle(HarnessGhostButtonStyle())

            Spacer()

            if case .downloading = controller.phase {
                Button("取消下载") {
                    controller.cancelDownload()
                }
                .buttonStyle(HarnessSecondaryButtonStyle())
            } else {
                Button("稍后") {
                    controller.isUpdateSheetPresented = false
                    dismiss()
                }
                .buttonStyle(HarnessSecondaryButtonStyle())
                .disabled(controller.isBusy)

                primaryActionButton(release: release)
            }
        }
    }

    @ViewBuilder
    private func primaryActionButton(release: AppReleaseInfo) -> some View {
        switch controller.phase {
        case .readyToInstall:
            if controller.isRunningFromAppBundle {
                Button("立即重启安装") {
                    controller.installPreparedUpdate()
                }
                .buttonStyle(HarnessPrimaryButtonStyle())
            } else {
                Button("在 Finder 显示") {
                    controller.revealPreparedApp()
                }
                .buttonStyle(HarnessPrimaryButtonStyle())
            }
        case .verifying, .installing:
            Button("处理中…") {}
                .buttonStyle(HarnessPrimaryButtonStyle())
                .disabled(true)
        default:
            Button(controller.isRunningFromAppBundle ? "立即更新并重启" : "下载并校验") {
                controller.downloadAndInstall(release)
            }
            .buttonStyle(HarnessPrimaryButtonStyle())
            .disabled(controller.isBusy)
        }
    }

    private var emptyStateView: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("软件更新")
                .font(.system(size: 16, weight: .semibold))
            Text(controller.statusSummary)
                .font(.system(size: 13))
                .foregroundStyle(.secondary)
            HStack {
                Spacer()
                Button("关闭") {
                    controller.isUpdateSheetPresented = false
                    dismiss()
                }
                .buttonStyle(HarnessSecondaryButtonStyle())
            }
        }
    }

    private static func formatByteCount(_ bytes: Int64) -> String {
        let formatter = ByteCountFormatter()
        formatter.allowedUnits = [.useMB, .useKB]
        formatter.countStyle = .file
        return formatter.string(fromByteCount: bytes)
    }

    private static let dateFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd"
        return f
    }()
}
