import Foundation
import Testing
@testable import TietiezhiHarnessCore

private final class UpdateMockURLProtocol: URLProtocol, @unchecked Sendable {
    private static let lock = NSLock()
    private nonisolated(unsafe) static var routes: [String: (statusCode: Int, data: Data)] = [:]

    static func register(url: URL, statusCode: Int, data: Data) {
        lock.withLock {
            routes[url.absoluteString] = (statusCode, data)
        }
    }

    static func reset() {
        lock.withLock {
            routes.removeAll()
        }
    }

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        guard let url = request.url else {
            client?.urlProtocol(self, didFailWithError: URLError(.badURL))
            return
        }
        let match = Self.lock.withLock { Self.routes[url.absoluteString] }
        let statusCode = match?.statusCode ?? 404
        let body = match?.data ?? Data()
        let headers = [
            "Content-Type": "application/octet-stream",
            "Content-Length": "\(body.count)",
        ]
        guard let response = HTTPURLResponse(
            url: url,
            statusCode: statusCode,
            httpVersion: "HTTP/1.1",
            headerFields: headers
        ) else {
            client?.urlProtocol(self, didFailWithError: URLError(.badServerResponse))
            return
        }
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        if !body.isEmpty {
            client?.urlProtocol(self, didLoad: body)
        }
        client?.urlProtocolDidFinishLoading(self)
    }

    override func stopLoading() {}
}

@Suite("App Update & GitHub Releases Tests", .serialized)
struct AppUpdateServiceTests {
    private func makeMockSession() -> URLSession {
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [UpdateMockURLProtocol.self]
        return URLSession(configuration: config)
    }

    @Test("AppVersion parses v-prefixed and bare versions and compares numerically")
    func versionParsingAndComparison() {
        let v1 = AppVersion(parsing: "0.1.2")
        let v2 = AppVersion(parsing: "v0.1.3")
        let v3 = AppVersion(parsing: "0.1.10")

        #expect(v1 != nil)
        #expect(v2 != nil)
        #expect(v3 != nil)
        #expect(v1! < v2!)
        #expect(v2! < v3!)
        #expect(AppVersion(parsing: "v0.1.3") == AppVersion(parsing: "0.1.3"))
        #expect(v2?.displayString == "0.1.3")
        #expect(v2?.tagString == "v0.1.3")
        #expect(AppVersion(parsing: "invalid") == nil)
        #expect(AppVersion(parsing: "0.1") == nil)
    }

    @Test("parseLatestRelease matches macOS arm64 zip asset and SHA256SUMS.txt")
    func parseReleasePayload() throws {
        let json = """
        {
          "tag_name": "v0.1.3",
          "name": "Tietiezhi Harness v0.1.3",
          "body": "## 更新内容\\n- 新增自动更新",
          "published_at": "2026-12-29T06:00:00Z",
          "html_url": "https://github.com/tietiezhi-1216/tietiezhi-harness/releases/tag/v0.1.3",
          "assets": [
            {
              "name": "SHA256SUMS.txt",
              "browser_download_url": "https://example.com/SHA256SUMS.txt",
              "size": 128
            },
            {
              "name": "Tietiezhi-Harness-v0.1.3-macOS-arm64.zip",
              "browser_download_url": "https://example.com/Tietiezhi-Harness-v0.1.3-macOS-arm64.zip",
              "size": 12345678
            }
          ]
        }
        """
        let info = try AppUpdateService.parseLatestRelease(data: Data(json.utf8))
        #expect(info.tagName == "v0.1.3")
        #expect(info.version == "0.1.3")
        #expect(info.archiveAssetName == "Tietiezhi-Harness-v0.1.3-macOS-arm64.zip")
        #expect(info.archiveSizeBytes == 12_345_678)
        #expect(info.checksumsDownloadURL?.absoluteString == "https://example.com/SHA256SUMS.txt")
        #expect(info.publishedAt != nil)
    }

    @Test("parseSHA256 handles standard double-space and binary asterisk formats")
    func parseSHA256Formats() {
        let expected = String(repeating: "a", count: 64)
        let other = String(repeating: "b", count: 64)
        let text = """
        \(other)  other-file.zip
        \(expected.uppercased())  Tietiezhi-Harness-v0.1.3-macOS-arm64.zip
        """
        #expect(
            AppUpdateService.parseSHA256(from: text, matchingFileName: "Tietiezhi-Harness-v0.1.3-macOS-arm64.zip")
                == expected
        )

        let starText = "\(expected) *dist/Tietiezhi-Harness-v0.1.3-macOS-arm64.zip\n"
        #expect(
            AppUpdateService.parseSHA256(from: starText, matchingFileName: "Tietiezhi-Harness-v0.1.3-macOS-arm64.zip")
                == expected
        )
        #expect(AppUpdateService.parseSHA256(from: text, matchingFileName: "missing.zip") == nil)
    }

    @Test("checkForUpdates distinguishes 404, newer release, and up-to-date release")
    func checkForUpdatesStates() async throws {
        UpdateMockURLProtocol.reset()
        defer { UpdateMockURLProtocol.reset() }

        let repo = "example/tietiezhi-test"
        let endpoint = URL(string: "https://api.github.com/repos/\(repo)/releases/latest")!
        let service = AppUpdateService(repository: repo, session: makeMockSession())

        // 1. 404 -> noPublishedRelease
        UpdateMockURLProtocol.register(url: endpoint, statusCode: 404, data: Data(#"{"message":"Not Found"}"#.utf8))
        let notFound = try await service.checkForUpdates(currentVersion: "0.1.3")
        #expect(notFound == .noPublishedRelease(currentVersion: "0.1.3"))

        // 2. Newer release -> updateAvailable
        let payload = """
        {
          "tag_name": "v0.1.5",
          "name": "Tietiezhi Harness v0.1.5",
          "body": "Release notes",
          "published_at": "2026-12-29T07:00:00Z",
          "html_url": "https://github.com/example/tietiezhi-test/releases/tag/v0.1.5",
          "assets": [
            {
              "name": "Tietiezhi-Harness-v0.1.5-macOS-arm64.zip",
              "browser_download_url": "https://example.com/Tietiezhi-Harness-v0.1.5-macOS-arm64.zip",
              "size": 1024
            }
          ]
        }
        """
        UpdateMockURLProtocol.register(url: endpoint, statusCode: 200, data: Data(payload.utf8))
        let available = try await service.checkForUpdates(currentVersion: "0.1.3")
        if case .updateAvailable(let cur, let release) = available {
            #expect(cur == "0.1.3")
            #expect(release.version == "0.1.5")
        } else {
            Issue.record("Expected updateAvailable, got \(available)")
        }

        // 3. Same or newer local build -> upToDate
        let upToDate = try await service.checkForUpdates(currentVersion: "0.1.5")
        #expect(upToDate == .upToDate(currentVersion: "0.1.5", latestVersion: "0.1.5"))
    }

    @Test("downloadAndPrepareUpdate verifies SHA-256 and extracts valid app bundle, rejecting tampered archives")
    func downloadVerifyAndExtract() async throws {
        UpdateMockURLProtocol.reset()
        defer { UpdateMockURLProtocol.reset() }

        let fm = FileManager.default
        let workDir = fm.temporaryDirectory.appendingPathComponent("tietiezhi-update-test-\(UUID().uuidString)", isDirectory: true)
        try fm.createDirectory(at: workDir, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: workDir) }

        // Build a real dummy Tietiezhi Harness.app zip via ditto
        let dummyApp = workDir.appendingPathComponent("Tietiezhi Harness.app", isDirectory: true)
        try fm.createDirectory(at: dummyApp.appendingPathComponent("Contents/MacOS", isDirectory: true), withIntermediateDirectories: true)
        try Data("hello".utf8).write(to: dummyApp.appendingPathComponent("Contents/Info.plist"))

        let zipURL = workDir.appendingPathComponent("Tietiezhi-Harness-v0.1.4-macOS-arm64.zip")
        let ditto = Process()
        ditto.executableURL = URL(fileURLWithPath: "/usr/bin/ditto")
        ditto.arguments = ["-c", "-k", "--keepParent", dummyApp.path, zipURL.path]
        try ditto.run()
        ditto.waitUntilExit()
        #expect(ditto.terminationStatus == 0)

        let zipData = try Data(contentsOf: zipURL)
        let validHash = try AppUpdateService.sha256Hex(ofFileAt: zipURL)
        let downloadURL = URL(string: "https://example.com/Tietiezhi-Harness-v0.1.4-macOS-arm64.zip")!
        let sumsURL = URL(string: "https://example.com/SHA256SUMS.txt")!

        UpdateMockURLProtocol.register(url: downloadURL, statusCode: 200, data: zipData)
        UpdateMockURLProtocol.register(
            url: sumsURL,
            statusCode: 200,
            data: Data("\(validHash)  Tietiezhi-Harness-v0.1.4-macOS-arm64.zip\n".utf8)
        )

        let release = AppReleaseInfo(
            tagName: "v0.1.4",
            version: "0.1.4",
            name: "Tietiezhi Harness v0.1.4",
            releaseNotes: "Notes",
            publishedAt: Date(),
            htmlURL: URL(string: "https://github.com/example/repo/releases/tag/v0.1.4")!,
            archiveAssetName: "Tietiezhi-Harness-v0.1.4-macOS-arm64.zip",
            archiveDownloadURL: downloadURL,
            archiveSizeBytes: Int64(zipData.count),
            checksumsDownloadURL: sumsURL
        )

        let service = AppUpdateService(repository: "example/repo", session: makeMockSession())
        let stagedApp = try await service.downloadAndPrepareUpdate(release: release, onProgress: { _ in })
        defer { try? fm.removeItem(at: stagedApp.deletingLastPathComponent().deletingLastPathComponent()) }
        #expect(stagedApp.lastPathComponent == "Tietiezhi Harness.app")
        #expect(fm.fileExists(atPath: stagedApp.appendingPathComponent("Contents/Info.plist").path))

        // Tamper checksum and expect checksumMismatch
        let wrongHash = String(repeating: "0", count: 64)
        UpdateMockURLProtocol.register(
            url: sumsURL,
            statusCode: 200,
            data: Data("\(wrongHash)  Tietiezhi-Harness-v0.1.4-macOS-arm64.zip\n".utf8)
        )
        await #expect(throws: AppUpdateError.checksumMismatch(expected: wrongHash, actual: validHash)) {
            _ = try await service.downloadAndPrepareUpdate(release: release, onProgress: { _ in })
        }
    }
}
