import AppKit
import Foundation
import Observation
import TietiezhiHarnessCore

/// Coordinates periodic & user-initiated GitHub Releases update checks,
/// download progress, SHA-256 verification, and atomic in-place app swap + relaunch.
@MainActor
@Observable
public final class AppUpdateController {
    public enum Phase: Equatable {
        case idle
        case checking
        case upToDate(latestVersion: String)
        case noPublishedRelease
        case available(AppReleaseInfo)
        case downloading(AppReleaseInfo, progress: Double)
        case verifying(AppReleaseInfo)
        case readyToInstall(AppReleaseInfo, stagedAppURL: URL)
        case installing(AppReleaseInfo)
        case failed(String)
    }

    private static let lastCheckKey = "TietiezhiHarness.Update.LastCheckedAt.v1"
    private static let skippedVersionKey = "TietiezhiHarness.Update.SkippedVersion.v1"
    private static let autoCheckIntervalSeconds: TimeInterval = 6 * 3600

    private let service: AppUpdateService

    public private(set) var phase: Phase = .idle
    public private(set) var availableRelease: AppReleaseInfo?
    public private(set) var lastCheckedAt: Date?
    public private(set) var skippedVersion: String?
    public var isUpdateSheetPresented = false

    @ObservationIgnored
    private var activeTask: Task<Void, Never>?

    public init(service: AppUpdateService = AppUpdateService()) {
        self.service = service
        if let ts = UserDefaults.standard.object(forKey: Self.lastCheckKey) as? TimeInterval, ts > 0 {
            self.lastCheckedAt = Date(timeIntervalSince1970: ts)
        }
        self.skippedVersion = UserDefaults.standard.string(forKey: Self.skippedVersionKey)
    }

    public var currentVersion: String {
        if let v = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String,
           !v.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return v
        }
        return "0.1.3"
    }

    public var currentBuild: String {
        if let b = Bundle.main.infoDictionary?["CFBundleVersion"] as? String,
           !b.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return b
        }
        return "0"
    }

    public var isRunningFromAppBundle: Bool {
        Bundle.main.bundleURL.pathExtension.lowercased() == "app"
    }

    public var isBusy: Bool {
        switch phase {
        case .checking, .downloading, .verifying, .installing:
            return true
        default:
            return false
        }
    }

    /// Visible banner release in sidebar (respects "跳过此版本").
    public var visibleSidebarRelease: AppReleaseInfo? {
        guard let release = availableRelease else { return nil }
        if let skipped = skippedVersion, skipped == release.version {
            return nil
        }
        return release
    }

    public var statusSummary: String {
        switch phase {
        case .idle:
            if let last = lastCheckedAt {
                return "上次检查：\(Self.shortDateTimeFormatter.string(from: last))"
            }
            return "通过 GitHub Releases 自动检查并校验更新包。"
        case .checking:
            return "正在连接 GitHub Releases 检查更新…"
        case .upToDate(let latest):
            return "当前已是最新版本（v\(latest)）。"
        case .noPublishedRelease:
            return "仓库尚未发布正式 Release，当前运行 v\(currentVersion)。"
        case .available(let release):
            return "发现新版本 v\(release.version)，可一键校验并安装。"
        case .downloading(let release, let progress):
            return "正在下载 v\(release.version)… \(Int((progress * 100).rounded()))%"
        case .verifying(let release):
            return "正在校验 v\(release.version) 的 SHA-256 并解压…"
        case .readyToInstall(let release, _):
            return "v\(release.version) 已下载并校验完成，可立即安装。"
        case .installing(let release):
            return "正在替换应用并重启至 v\(release.version)…"
        case .failed(let message):
            return message
        }
    }

    public func checkForUpdates(userInitiated: Bool) async {
        if isBusy { return }
        if !userInitiated, let last = lastCheckedAt,
           Date().timeIntervalSince(last) < Self.autoCheckIntervalSeconds {
            return
        }

        if userInitiated {
            phase = .checking
        }

        do {
            let result = try await service.checkForUpdates(currentVersion: currentVersion)
            let now = Date()
            lastCheckedAt = now
            UserDefaults.standard.set(now.timeIntervalSince1970, forKey: Self.lastCheckKey)

            switch result {
            case .upToDate(_, let latest):
                availableRelease = nil
                if userInitiated {
                    phase = .upToDate(latestVersion: latest)
                }
            case .noPublishedRelease:
                availableRelease = nil
                if userInitiated {
                    phase = .noPublishedRelease
                }
            case .updateAvailable(_, let release):
                availableRelease = release
                if userInitiated {
                    if skippedVersion == release.version {
                        skippedVersion = nil
                        UserDefaults.standard.removeObject(forKey: Self.skippedVersionKey)
                    }
                    phase = .available(release)
                    isUpdateSheetPresented = true
                } else if skippedVersion != release.version {
                    phase = .available(release)
                }
            }
        } catch {
            if userInitiated {
                phase = .failed(error.localizedDescription)
            }
        }
    }

    public func presentUpdateSheet() {
        if availableRelease != nil {
            isUpdateSheetPresented = true
        }
    }

    public func downloadAndInstall(_ release: AppReleaseInfo) {
        guard !isBusy else { return }
        activeTask?.cancel()
        phase = .downloading(release, progress: 0)

        let serviceRef = service
        activeTask = Task { [weak self] in
            guard let self else { return }
            do {
                let stagedAppURL = try await serviceRef.downloadAndPrepareUpdate(
                    release: release,
                    onVerifying: { [weak self] in
                        Task { @MainActor [weak self] in
                            self?.phase = .verifying(release)
                        }
                    },
                    onProgress: { [weak self] progress in
                        Task { @MainActor [weak self] in
                            self?.phase = .downloading(release, progress: progress)
                        }
                    }
                )
                guard !Task.isCancelled else { return }
                self.phase = .readyToInstall(release, stagedAppURL: stagedAppURL)
                if self.isRunningFromAppBundle {
                    self.installPreparedUpdate()
                }
            } catch {
                guard !Task.isCancelled else { return }
                self.phase = .failed(error.localizedDescription)
            }
        }
    }

    public func installPreparedUpdate() {
        guard case .readyToInstall(let release, let stagedAppURL) = phase else { return }
        let targetAppURL = Bundle.main.bundleURL
        phase = .installing(release)
        do {
            try AppUpdateService.installAndRelaunch(
                stagedAppURL: stagedAppURL,
                currentAppURL: targetAppURL
            )
            NSApplication.shared.terminate(nil)
        } catch {
            phase = .failed(error.localizedDescription)
        }
    }

    public func revealPreparedApp() {
        guard case .readyToInstall(_, let stagedAppURL) = phase else { return }
        NSWorkspace.shared.activateFileViewerSelecting([stagedAppURL])
    }

    public func skipVersion(_ version: String) {
        skippedVersion = version
        UserDefaults.standard.set(version, forKey: Self.skippedVersionKey)
        isUpdateSheetPresented = false
    }

    public func openReleasePage(_ release: AppReleaseInfo) {
        NSWorkspace.shared.open(release.htmlURL)
    }

    public func cancelDownload() {
        activeTask?.cancel()
        activeTask = nil
        if let release = availableRelease {
            phase = .available(release)
        } else {
            phase = .idle
        }
    }

    private static let shortDateTimeFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "MM-dd HH:mm"
        return f
    }()
}
