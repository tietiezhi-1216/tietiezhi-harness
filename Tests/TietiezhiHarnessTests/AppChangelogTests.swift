import Foundation
import Testing
@testable import TietiezhiHarnessCore

@Suite("AppChangelog Decoding & Loading")
struct AppChangelogTests {
    @Test("Decodes valid changelog.json document and formats dates")
    func decodesValidChangelog() throws {
        let json = """
        {
          "max_entries": 100,
          "entries": [
            {
              "version": "0.1.4",
              "date": "2026-12-29T09:15:30.250Z",
              "title": "设置新增关于页面",
              "prs": [
                {
                  "number": 5,
                  "url": "https://github.com/tietiezhi-1216/tietiezhi-harness/pull/5"
                }
              ],
              "categories": [
                {
                  "label": "新增",
                  "items": [
                    "在设置弹窗新增关于页面",
                    "内置最近更新记录展示"
                  ]
                }
              ]
            },
            {
              "version": "0.1.3",
              "date": "2026-12-29T06:49:42Z",
              "title": "首个可用版本",
              "prs": [],
              "categories": []
            }
          ]
        }
        """

        let entries = AppChangelogLoader.decode(data: Data(json.utf8))
        #expect(entries.count == 2)
        #expect(entries[0].id == "0.1.4")
        #expect(entries[0].title == "设置新增关于页面")
        #expect(entries[0].prs.first?.number == 5)
        #expect(entries[0].categories.first?.label == "新增")
        #expect(entries[0].categories.first?.items.count == 2)
        #expect(entries[0].formattedDate.count == 10)
        #expect(entries[0].formattedDate.hasPrefix("2026-12-"))
        #expect(entries[1].formattedDate.hasPrefix("2026-12-"))
    }

    @Test("Returns empty array for invalid JSON, empty data, or missing URL")
    func gracefullyHandlesInvalidInputs() {
        #expect(AppChangelogLoader.decode(data: Data()).isEmpty)
        #expect(AppChangelogLoader.decode(data: Data("{not-valid-json".utf8)).isEmpty)

        let missingURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("missing-changelog-\(UUID().uuidString).json")
        #expect(AppChangelogLoader.load(from: missingURL).isEmpty)
    }

    @Test("Falls back to working directory changelog.json when bundle lacks resource")
    func loadsFromFallbackDirectory() throws {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("changelog-fallback-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }

        let payload = """
        {
          "max_entries": 100,
          "entries": [
            {
              "version": "0.1.2",
              "date": "2026-12-29T02:50:56Z",
              "title": "新增月光水母主题提示音",
              "prs": [],
              "categories": [
                { "label": "新增", "items": ["月光水母提示音"] }
              ]
            }
          ]
        }
        """
        try payload.write(
            to: dir.appendingPathComponent("changelog.json"),
            atomically: true,
            encoding: .utf8
        )

        let entries = AppChangelogLoader.loadBundledEntries(
            bundle: Bundle(for: BundleAnchor.self),
            fallbackWorkingDirectory: dir
        )
        #expect(entries.count == 1)
        #expect(entries.first?.version == "0.1.2")
    }
}

private final class BundleAnchor {}
