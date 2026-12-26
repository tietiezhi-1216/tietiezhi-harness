import Foundation
import SwiftUI

public struct FileNodeItem: Identifiable, Hashable, Sendable {
    public let id: String
    public let name: String
    public let path: String
    public let isDirectory: Bool

    public init(path: String, name: String, isDirectory: Bool) {
        self.id = path
        self.path = path
        self.name = name
        self.isDirectory = isDirectory
    }
}

@MainActor
private final class FileBrowserState: ObservableObject {
    @Published var rootEntries: [FileNodeItem] = []
    @Published var childrenByPath: [String: [FileNodeItem]] = [:]
    @Published var expandedPaths: Set<String> = []
    @Published var isLoading = false
}

public struct FileBrowserSidebarView: View {
    public let workspacePath: String
    public let onSelectFile: (String) -> Void

    @StateObject private var state = FileBrowserState()

    nonisolated private static let skippedDirectories: Set<String> = [
        ".git", ".build", "node_modules", ".worktrees", "DerivedData", ".swiftpm"
    ]

    public init(workspacePath: String, onSelectFile: @escaping (String) -> Void) {
        self.workspacePath = workspacePath
        self.onSelectFile = onSelectFile
    }

    public var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text("工作区文件")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                Spacer()
                Button {
                    Task { await reloadRoot() }
                } label: {
                    Image(systemName: "arrow.clockwise")
                        .font(.caption)
                }
                .buttonStyle(.borderless)
                .help("刷新目录树")
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 6)

            Divider()

            if state.isLoading && state.rootEntries.isEmpty {
                ProgressView("正在读取目录…")
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if state.rootEntries.isEmpty {
                ContentUnavailableView("目录为空", systemImage: "folder", description: Text(workspacePath))
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                List {
                    ForEach(state.rootEntries) { entry in
                        FileTreeRow(
                            item: entry,
                            depth: 0,
                            expandedPaths: state.expandedPaths,
                            childrenByPath: state.childrenByPath,
                            onToggleDirectory: toggleDirectory,
                            onSelectFile: onSelectFile
                        )
                    }
                }
                .listStyle(.sidebar)
            }
        }
        .task(id: workspacePath) {
            await reloadRoot()
        }
    }

    private func reloadRoot() async {
        state.isLoading = true
        let root = workspacePath
        let loaded = await Task.detached(priority: .userInitiated) {
            Self.readDirectory(at: root)
        }.value
        state.rootEntries = loaded
        state.childrenByPath = [:]
        state.expandedPaths = []
        state.isLoading = false
    }

    private func toggleDirectory(_ item: FileNodeItem) {
        if state.expandedPaths.contains(item.path) {
            state.expandedPaths.remove(item.path)
            return
        }
        state.expandedPaths.insert(item.path)
        if state.childrenByPath[item.path] == nil {
            let path = item.path
            Task {
                let kids = await Task.detached(priority: .userInitiated) {
                    Self.readDirectory(at: path)
                }.value
                state.childrenByPath[path] = kids
            }
        }
    }

    private nonisolated static func readDirectory(at path: String) -> [FileNodeItem] {
        let url = URL(fileURLWithPath: path)
        let keys: Set<URLResourceKey> = [.isDirectoryKey, .nameKey]
        guard let urls = try? FileManager.default.contentsOfDirectory(
            at: url,
            includingPropertiesForKeys: Array(keys),
            options: [.skipsPackageDescendants]
        ) else {
            return []
        }

        var items: [FileNodeItem] = []
        for childURL in urls {
            let name = childURL.lastPathComponent
            let values = try? childURL.resourceValues(forKeys: keys)
            let isDir = values?.isDirectory ?? false
            if isDir && skippedDirectories.contains(name) {
                continue
            }
            if name == ".DS_Store" { continue }
            items.append(FileNodeItem(path: childURL.path, name: name, isDirectory: isDir))
        }

        return items.sorted { lhs, rhs in
            if lhs.isDirectory != rhs.isDirectory {
                return lhs.isDirectory && !rhs.isDirectory
            }
            return lhs.name.localizedStandardCompare(rhs.name) == .orderedAscending
        }
    }
}

private struct FileTreeRow: View {
    let item: FileNodeItem
    let depth: Int
    let expandedPaths: Set<String>
    let childrenByPath: [String: [FileNodeItem]]
    let onToggleDirectory: (FileNodeItem) -> Void
    let onSelectFile: (String) -> Void

    var body: some View {
        Group {
            if item.isDirectory {
                let isExpanded = expandedPaths.contains(item.path)
                Button {
                    onToggleDirectory(item)
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: isExpanded ? "chevron.down" : "chevron.right")
                            .font(.system(size: 9, weight: .semibold))
                            .foregroundStyle(.secondary)
                            .frame(width: 10)
                        Image(systemName: isExpanded ? "folder.fill" : "folder")
                            .foregroundStyle(Color.accentColor)
                        Text(item.name)
                            .lineLimit(1)
                            .truncationMode(.middle)
                        Spacer()
                    }
                    .padding(.leading, CGFloat(depth) * 12)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)

                if isExpanded {
                    if let kids = childrenByPath[item.path] {
                        ForEach(kids) { kid in
                            FileTreeRow(
                                item: kid,
                                depth: depth + 1,
                                expandedPaths: expandedPaths,
                                childrenByPath: childrenByPath,
                                onToggleDirectory: onToggleDirectory,
                                onSelectFile: onSelectFile
                            )
                        }
                    } else {
                        Text("加载中…")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                            .padding(.leading, CGFloat(depth + 1) * 12 + 16)
                    }
                }
            } else {
                Button {
                    onSelectFile(item.path)
                } label: {
                    HStack(spacing: 6) {
                        Spacer().frame(width: 10)
                        Image(systemName: iconName(for: item.name))
                            .foregroundStyle(.secondary)
                        Text(item.name)
                            .lineLimit(1)
                            .truncationMode(.middle)
                        Spacer()
                    }
                    .padding(.leading, CGFloat(depth) * 12)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
    }

    private func iconName(for fileName: String) -> String {
        let ext = (fileName as NSString).pathExtension.lowercased()
        switch ext {
        case "swift": return "swift"
        case "md", "markdown": return "doc.richtext"
        case "json", "plist", "yml", "yaml": return "curlybraces"
        case "sh", "zsh", "py": return "terminal"
        default: return "doc.text"
        }
    }
}
