import CryptoKit
import Foundation

/// Semantic version (`0.1.<n>` or `v0.1.<n>`) used to compare local and GitHub Release builds.
public struct AppVersion: Comparable, Hashable, Codable, Sendable {
    public let major: Int
    public let minor: Int
    public let patch: Int

    public init(major: Int, minor: Int, patch: Int) {
        self.major = major
        self.minor = minor
        self.patch = patch
    }

    public init?(parsing raw: String) {
        var trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.hasPrefix("v") || trimmed.hasPrefix("V") {
            trimmed.removeFirst()
        }
        let parts = trimmed.split(separator: ".", omittingEmptySubsequences: false)
        guard parts.count == 3,
              let maj = Int(parts[0]), maj >= 0,
              let min = Int(parts[1]), min >= 0,
              let pat = Int(parts[2]), pat >= 0 else {
            return nil
        }
        self.major = maj
        self.minor = min
        self.patch = pat
    }

    public var displayString: String {
        "\(major).\(minor).\(patch)"
    }

    public var tagString: String {
        "v\(displayString)"
    }

    public static func < (lhs: AppVersion, rhs: AppVersion) -> Bool {
        (lhs.major, lhs.minor, lhs.patch) < (rhs.major, rhs.minor, rhs.patch)
    }
}

/// Parsed metadata for a published GitHub Release containing a macOS `.zip` bundle.
public struct AppReleaseInfo: Equatable, Codable, Sendable {
    public let tagName: String
    public let version: String
    public let name: String
    public let releaseNotes: String
    public let publishedAt: Date?
    public let htmlURL: URL
    public let archiveAssetName: String
    public let archiveDownloadURL: URL
    public let archiveSizeBytes: Int64
    public let checksumsDownloadURL: URL?

    public init(
        tagName: String,
        version: String,
        name: String,
        releaseNotes: String,
        publishedAt: Date?,
        htmlURL: URL,
        archiveAssetName: String,
        archiveDownloadURL: URL,
        archiveSizeBytes: Int64,
        checksumsDownloadURL: URL?
    ) {
        self.tagName = tagName
        self.version = version
        self.name = name
        self.releaseNotes = releaseNotes
        self.publishedAt = publishedAt
        self.htmlURL = htmlURL
        self.archiveAssetName = archiveAssetName
        self.archiveDownloadURL = archiveDownloadURL
        self.archiveSizeBytes = archiveSizeBytes
        self.checksumsDownloadURL = checksumsDownloadURL
    }
}

/// Result of checking GitHub Releases against the currently installed version.
public enum AppUpdateCheckResult: Equatable, Sendable {
    case upToDate(currentVersion: String, latestVersion: String)
    case updateAvailable(currentVersion: String, release: AppReleaseInfo)
    case noPublishedRelease(currentVersion: String)
}

/// Errors raised while querying, downloading, verifying, extracting, or installing an update.
public enum AppUpdateError: LocalizedError, Equatable, Sendable {
    case invalidResponse
    case httpError(statusCode: Int, message: String)
    case missingArchiveAsset(tagName: String)
    case checksumParseFailed(fileName: String)
    case checksumMismatch(expected: String, actual: String)
    case extractionFailed(String)
    case missingAppBundleInArchive
    case notRunningFromAppBundle
    case destinationNotWritable(String)
    case installFailed(String)

    public var errorDescription: String? {
        switch self {
        case .invalidResponse:
            return "更新服务器返回了无效响应。"
        case .httpError(let statusCode, let message):
            let detail = message.isEmpty ? "HTTP \(statusCode)" : "HTTP \(statusCode)：\(message)"
            return "检查或下载更新失败（\(detail)）。"
        case .missingArchiveAsset(let tagName):
            return "版本 \(tagName) 尚未包含 macOS 压缩包产物。"
        case .checksumParseFailed(let fileName):
            return "无法从 SHA256SUMS.txt 中解析 \(fileName) 的校验值。"
        case .checksumMismatch(let expected, let actual):
            return "安装包 SHA-256 校验失败（期望 \(expected.prefix(12))…，实际 \(actual.prefix(12))…）。"
        case .extractionFailed(let detail):
            return "解压更新包失败：\(detail)"
        case .missingAppBundleInArchive:
            return "更新压缩包内未找到 Tietiezhi Harness.app。"
        case .notRunningFromAppBundle:
            return "当前并非从 .app 应用包运行，无法自动覆盖安装。"
        case .destinationNotWritable(let path):
            return "当前应用目录无写入权限（\(path)），请手动从 Release 页面下载替换。"
        case .installFailed(let detail):
            return "启动更新安装器失败：\(detail)"
        }
    }
}

/// Native GitHub Releases updater with streaming progress, SHA-256 verification,
/// `ditto` bundle extraction, and safe atomic swap + relaunch.
public struct AppUpdateService: Sendable {
    public static let defaultRepository = "tietiezhi-1216/tietiezhi-harness"

    public let repository: String
    private let session: URLSession

    public init(repository: String = Self.defaultRepository, session: URLSession = .shared) {
        self.repository = repository
        self.session = session
    }

    public func checkForUpdates(currentVersion: String) async throws -> AppUpdateCheckResult {
        guard let url = URL(string: "https://api.github.com/repos/\(repository)/releases/latest") else {
            throw AppUpdateError.invalidResponse
        }
        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        request.cachePolicy = .reloadIgnoringLocalCacheData
        request.timeoutInterval = 20
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        request.setValue("2022-11-28", forHTTPHeaderField: "X-GitHub-Api-Version")
        request.setValue("Tietiezhi-Harness/\(currentVersion)", forHTTPHeaderField: "User-Agent")

        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse else {
            throw AppUpdateError.invalidResponse
        }
        if http.statusCode == 404 {
            return .noPublishedRelease(currentVersion: currentVersion)
        }
        guard (200..<300).contains(http.statusCode) else {
            let msg = Self.extractGitHubMessage(from: data)
            throw AppUpdateError.httpError(statusCode: http.statusCode, message: msg)
        }

        let release = try Self.parseLatestRelease(data: data)
        if Self.isNewer(candidate: release.version, than: currentVersion) {
            return .updateAvailable(currentVersion: currentVersion, release: release)
        }
        return .upToDate(currentVersion: currentVersion, latestVersion: release.version)
    }

    /// Downloads the release `.zip`, verifies `SHA256SUMS.txt` when present, extracts via `/usr/bin/ditto`,
    /// and returns the staged `.app` bundle URL ready for atomic installation.
    public func downloadAndPrepareUpdate(
        release: AppReleaseInfo,
        onVerifying: (@Sendable () -> Void)? = nil,
        onProgress: @escaping @Sendable (Double) -> Void
    ) async throws -> URL {
        let fm = FileManager.default
        let stagingDir = fm.temporaryDirectory
            .appendingPathComponent("TietiezhiHarnessUpdate-\(UUID().uuidString)", isDirectory: true)
        try fm.createDirectory(at: stagingDir, withIntermediateDirectories: true)

        do {
            var request = URLRequest(url: release.archiveDownloadURL)
            request.cachePolicy = .reloadIgnoringLocalCacheData
            request.timeoutInterval = 300
            request.setValue("Tietiezhi-Harness", forHTTPHeaderField: "User-Agent")

            let delegate = DownloadProgressDelegate(
                fallbackTotalBytes: release.archiveSizeBytes,
                onProgress: onProgress
            )
            let (tempFileURL, response) = try await session.download(for: request, delegate: delegate)
            guard let http = response as? HTTPURLResponse else {
                throw AppUpdateError.invalidResponse
            }
            guard (200..<300).contains(http.statusCode) else {
                throw AppUpdateError.httpError(statusCode: http.statusCode, message: "下载安装包失败")
            }

            let zipURL = stagingDir.appendingPathComponent(release.archiveAssetName)
            if fm.fileExists(atPath: zipURL.path) {
                try fm.removeItem(at: zipURL)
            }
            try fm.moveItem(at: tempFileURL, to: zipURL)
            onProgress(1.0)
            onVerifying?()

            if let checksumsURL = release.checksumsDownloadURL {
                var sumRequest = URLRequest(url: checksumsURL)
                sumRequest.cachePolicy = .reloadIgnoringLocalCacheData
                sumRequest.timeoutInterval = 30
                sumRequest.setValue("Tietiezhi-Harness", forHTTPHeaderField: "User-Agent")
                let (sumData, sumResponse) = try await session.data(for: sumRequest)
                guard let sumHTTP = sumResponse as? HTTPURLResponse,
                      (200..<300).contains(sumHTTP.statusCode) else {
                    let code = (sumResponse as? HTTPURLResponse)?.statusCode ?? 0
                    throw AppUpdateError.httpError(statusCode: code, message: "下载 SHA256SUMS.txt 失败")
                }
                let sumText = String(data: sumData, encoding: .utf8) ?? ""
                guard let expectedHash = Self.parseSHA256(from: sumText, matchingFileName: release.archiveAssetName) else {
                    throw AppUpdateError.checksumParseFailed(fileName: release.archiveAssetName)
                }
                let actualHash = try Self.sha256Hex(ofFileAt: zipURL)
                guard actualHash.caseInsensitiveCompare(expectedHash) == .orderedSame else {
                    throw AppUpdateError.checksumMismatch(expected: expectedHash, actual: actualHash)
                }
            }

            let extractDir = stagingDir.appendingPathComponent("extracted", isDirectory: true)
            try fm.createDirectory(at: extractDir, withIntermediateDirectories: true)
            try await Self.extractZipWithDitto(zipURL: zipURL, destinationDir: extractDir)

            guard let stagedAppURL = Self.locateAppBundle(in: extractDir) else {
                throw AppUpdateError.missingAppBundleInArchive
            }
            return stagedAppURL
        } catch {
            try? fm.removeItem(at: stagingDir)
            throw error
        }
    }

    /// Spawns a detached shell helper that waits for `currentPID` to exit, atomically swaps
    /// `stagedAppURL` into `currentAppURL` (with rollback backup), cleans temp files, and launches the app.
    public static func installAndRelaunch(
        stagedAppURL: URL,
        currentAppURL: URL,
        currentPID: Int32 = ProcessInfo.processInfo.processIdentifier
    ) throws {
        guard currentAppURL.pathExtension.lowercased() == "app" else {
            throw AppUpdateError.notRunningFromAppBundle
        }
        guard stagedAppURL.pathExtension.lowercased() == "app",
              FileManager.default.fileExists(atPath: stagedAppURL.path) else {
            throw AppUpdateError.missingAppBundleInArchive
        }
        let parentDir = currentAppURL.deletingLastPathComponent()
        guard FileManager.default.isWritableFile(atPath: parentDir.path) else {
            throw AppUpdateError.destinationNotWritable(parentDir.path)
        }

        let stagingRoot = stagedAppURL
            .deletingLastPathComponent()
            .deletingLastPathComponent()

        let scriptURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("tietiezhi-apply-update-\(UUID().uuidString).sh")
        let script = """
        #!/bin/sh
        set -u
        PID="$1"
        STAGED_APP="$2"
        TARGET_APP="$3"
        STAGING_ROOT="$4"
        BACKUP_APP="${TARGET_APP}.previous.$$"

        # Wait up to 30 seconds for the current app process to exit cleanly.
        COUNT=0
        while kill -0 "$PID" 2>/dev/null; do
            if [ "$COUNT" -ge 300 ]; then
                break
            fi
            sleep 0.1
            COUNT=$((COUNT + 1))
        done

        if [ -d "$TARGET_APP" ]; then
            mv "$TARGET_APP" "$BACKUP_APP" || exit 1
        fi

        if ! mv "$STAGED_APP" "$TARGET_APP"; then
            if [ -d "$BACKUP_APP" ]; then
                mv "$BACKUP_APP" "$TARGET_APP" || true
            fi
            exit 1
        fi

        rm -rf "$BACKUP_APP" "$STAGING_ROOT"
        open "$TARGET_APP"
        rm -f "$0"
        """
        do {
            try script.write(to: scriptURL, atomically: true, encoding: .utf8)
            try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: scriptURL.path)
            let proc = Process()
            proc.executableURL = URL(fileURLWithPath: "/bin/sh")
            proc.arguments = [
                scriptURL.path,
                String(currentPID),
                stagedAppURL.path,
                currentAppURL.path,
                stagingRoot.path,
            ]
            proc.standardInput = FileHandle.nullDevice
            proc.standardOutput = FileHandle.nullDevice
            proc.standardError = FileHandle.nullDevice
            try proc.run()
        } catch {
            try? FileManager.default.removeItem(at: scriptURL)
            throw AppUpdateError.installFailed(error.localizedDescription)
        }
    }

    // MARK: - Pure Testable Helpers

    public static func isNewer(candidate: String, than current: String) -> Bool {
        guard let candidateVer = AppVersion(parsing: candidate),
              let currentVer = AppVersion(parsing: current) else {
            return false
        }
        return candidateVer > currentVer
    }

    public static func parseLatestRelease(data: Data) throws -> AppReleaseInfo {
        let dto: GitHubReleaseDTO
        do {
            dto = try JSONDecoder().decode(GitHubReleaseDTO.self, from: data)
        } catch {
            throw AppUpdateError.invalidResponse
        }

        let normalizedVersion: String
        if let parsed = AppVersion(parsing: dto.tagName) {
            normalizedVersion = parsed.displayString
        } else {
            let stripped = dto.tagName.trimmingCharacters(in: .whitespacesAndNewlines)
            normalizedVersion = stripped.hasPrefix("v") ? String(stripped.dropFirst()) : stripped
        }

        let archiveAsset = dto.assets.first(where: { $0.name.hasSuffix("-macOS-arm64.zip") })
            ?? dto.assets.first(where: { $0.name.lowercased().hasSuffix(".zip") })
        guard let archiveAsset,
              let archiveURL = URL(string: archiveAsset.browserDownloadURL),
              let htmlURL = URL(string: dto.htmlURL) else {
            throw AppUpdateError.missingArchiveAsset(tagName: dto.tagName)
        }

        let checksumsURL = dto.assets
            .first(where: { $0.name == "SHA256SUMS.txt" })
            .flatMap { URL(string: $0.browserDownloadURL) }

        let publishedDate = dto.publishedAt.flatMap(parseISO8601Date)
        let title = (dto.name?.trimmingCharacters(in: .whitespacesAndNewlines)).flatMap { $0.isEmpty ? nil : $0 }
            ?? "Tietiezhi Harness \(dto.tagName)"
        let notes = dto.body?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""

        return AppReleaseInfo(
            tagName: dto.tagName,
            version: normalizedVersion,
            name: title,
            releaseNotes: notes,
            publishedAt: publishedDate,
            htmlURL: htmlURL,
            archiveAssetName: archiveAsset.name,
            archiveDownloadURL: archiveURL,
            archiveSizeBytes: archiveAsset.size,
            checksumsDownloadURL: checksumsURL
        )
    }

    public static func parseSHA256(from text: String, matchingFileName: String) -> String? {
        let targetBase = URL(fileURLWithPath: matchingFileName).lastPathComponent
        for rawLine in text.split(whereSeparator: \.isNewline) {
            let line = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !line.isEmpty else { continue }
            guard let splitIdx = line.firstIndex(where: { $0 == " " || $0 == "\t" }) else { continue }
            let hash = String(line[..<splitIdx]).lowercased()
            guard hash.count == 64, hash.allSatisfy({ $0.isHexDigit }) else { continue }
            var filePart = line[splitIdx...].trimmingCharacters(in: .whitespaces)
            if filePart.hasPrefix("*") {
                filePart.removeFirst()
            }
            if filePart == matchingFileName || URL(fileURLWithPath: filePart).lastPathComponent == targetBase {
                return hash
            }
        }
        return nil
    }

    public static func sha256Hex(ofFileAt url: URL) throws -> String {
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        var hasher = SHA256()
        while true {
            let chunk = try handle.read(upToCount: 65_536) ?? Data()
            if chunk.isEmpty { break }
            hasher.update(data: chunk)
        }
        let digest = hasher.finalize()
        return digest.map { String(format: "%02x", $0) }.joined()
    }

    private static func extractZipWithDitto(zipURL: URL, destinationDir: URL) async throws {
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            let proc = Process()
            proc.executableURL = URL(fileURLWithPath: "/usr/bin/ditto")
            proc.arguments = ["-x", "-k", zipURL.path, destinationDir.path]
            let stderrPipe = Pipe()
            proc.standardOutput = FileHandle.nullDevice
            proc.standardError = stderrPipe
            proc.terminationHandler = { finished in
                if finished.terminationStatus == 0 {
                    continuation.resume()
                } else {
                    let errData = stderrPipe.fileHandleForReading.readDataToEndOfFile()
                    let errMsg = String(data: errData, encoding: .utf8)?
                        .trimmingCharacters(in: .whitespacesAndNewlines) ?? "ditto exited with \(finished.terminationStatus)"
                    continuation.resume(throwing: AppUpdateError.extractionFailed(errMsg))
                }
            }
            do {
                try proc.run()
            } catch {
                continuation.resume(throwing: AppUpdateError.extractionFailed(error.localizedDescription))
            }
        }
    }

    private static func locateAppBundle(in directory: URL) -> URL? {
        let fm = FileManager.default
        guard let items = try? fm.contentsOfDirectory(
            at: directory,
            includingPropertiesForKeys: [.isDirectoryKey],
            options: [.skipsHiddenFiles]
        ) else {
            return nil
        }
        if let exact = items.first(where: { $0.lastPathComponent == "Tietiezhi Harness.app" }) {
            return exact
        }
        return items.first(where: { $0.pathExtension.lowercased() == "app" })
    }

    private static func parseISO8601Date(_ raw: String) -> Date? {
        let withFrac = ISO8601DateFormatter()
        withFrac.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let d = withFrac.date(from: raw) { return d }
        let basic = ISO8601DateFormatter()
        basic.formatOptions = [.withInternetDateTime]
        return basic.date(from: raw)
    }

    private static func extractGitHubMessage(from data: Data) -> String {
        struct ErrorBody: Decodable { let message: String? }
        return (try? JSONDecoder().decode(ErrorBody.self, from: data).message)?
            .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
    }
}

private struct GitHubReleaseDTO: Decodable {
    struct Asset: Decodable {
        let name: String
        let browserDownloadURL: String
        let size: Int64

        private enum CodingKeys: String, CodingKey {
            case name
            case browserDownloadURL = "browser_download_url"
            case size
        }
    }

    let tagName: String
    let name: String?
    let body: String?
    let publishedAt: String?
    let htmlURL: String
    let assets: [Asset]

    private enum CodingKeys: String, CodingKey {
        case tagName = "tag_name"
        case name
        case body
        case publishedAt = "published_at"
        case htmlURL = "html_url"
        case assets
    }
}

private final class DownloadProgressDelegate: NSObject, URLSessionDownloadDelegate, @unchecked Sendable {
    private let fallbackTotalBytes: Int64
    private let onProgress: @Sendable (Double) -> Void
    private let lock = NSLock()
    private var lastReportedProgress: Double = -1

    init(fallbackTotalBytes: Int64, onProgress: @escaping @Sendable (Double) -> Void) {
        self.fallbackTotalBytes = fallbackTotalBytes
        self.onProgress = onProgress
    }

    func urlSession(
        _ session: URLSession,
        downloadTask: URLSessionDownloadTask,
        didWriteData bytesWritten: Int64,
        totalBytesWritten: Int64,
        totalBytesExpectedToWrite: Int64
    ) {
        let denominator = totalBytesExpectedToWrite > 0 ? totalBytesExpectedToWrite : fallbackTotalBytes
        guard denominator > 0 else { return }
        let ratio = min(0.99, max(0.0, Double(totalBytesWritten) / Double(denominator)))
        let shouldEmit: Bool = lock.withLock {
            if lastReportedProgress < 0 || abs(ratio - lastReportedProgress) >= 0.01 {
                lastReportedProgress = ratio
                return true
            }
            return false
        }
        if shouldEmit {
            onProgress(ratio)
        }
    }

    func urlSession(
        _ session: URLSession,
        downloadTask: URLSessionDownloadTask,
        didFinishDownloadingTo location: URL
    ) {
        // Handled by the async `session.download(for:delegate:)` return value.
    }
}
