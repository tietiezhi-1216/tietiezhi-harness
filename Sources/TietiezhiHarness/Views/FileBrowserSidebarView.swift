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
    @Published var filteredEntries: [FileNodeItem] = []
    @Published var hoveredPath: String?
    @Published var isLoading = false
}

/// Clean embeddable project folder tree with VS Code Material Icon Theme folder icons,
/// instant recursive filename filtering (`filterQuery`), and manual refresh (`refreshToken`).
public struct FileBrowserSidebarView: View {
    public let workspacePath: String
    public var selectedPath: String?
    public var filterQuery: String
    public var refreshToken: UUID
    public let onSelectFile: (String) -> Void

    @StateObject private var state = FileBrowserState()

    nonisolated private static let skippedDirectories: Set<String> = [
        ".git", ".build", "node_modules", ".worktrees", "DerivedData", ".swiftpm"
    ]

    public init(
        workspacePath: String,
        selectedPath: String? = nil,
        filterQuery: String = "",
        refreshToken: UUID = UUID(),
        onSelectFile: @escaping (String) -> Void
    ) {
        self.workspacePath = workspacePath
        self.selectedPath = selectedPath
        self.filterQuery = filterQuery
        self.refreshToken = refreshToken
        self.onSelectFile = onSelectFile
    }

    private var trimmedQuery: String {
        filterQuery.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 1) {
            if !trimmedQuery.isEmpty {
                if state.filteredEntries.isEmpty {
                    Text("无匹配文件")
                        .font(.system(size: 11.5))
                        .foregroundStyle(HarnessTheme.tertiaryText)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                } else {
                    ForEach(state.filteredEntries) { entry in
                        FilteredFileResultRow(
                            item: entry,
                            workspaceRoot: workspacePath,
                            isSelected: !entry.isDirectory && selectedPath == entry.path,
                            hoveredPath: $state.hoveredPath,
                            onSelectFile: onSelectFile
                        )
                    }
                }
            } else if state.isLoading && state.rootEntries.isEmpty {
                HStack(spacing: 6) {
                    ProgressView().scaleEffect(0.5)
                    Text("读取目录中…")
                        .font(.system(size: 11.5))
                        .foregroundStyle(HarnessTheme.tertiaryText)
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
            } else if state.rootEntries.isEmpty {
                Text("目录为空")
                    .font(.system(size: 11.5))
                    .foregroundStyle(HarnessTheme.tertiaryText)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
            } else {
                ForEach(state.rootEntries) { entry in
                    FileTreeRow(
                        item: entry,
                        depth: 0,
                        selectedPath: selectedPath,
                        hoveredPath: $state.hoveredPath,
                        expandedPaths: state.expandedPaths,
                        childrenByPath: state.childrenByPath,
                        onToggleDirectory: toggleDirectory,
                        onSelectFile: onSelectFile
                    )
                }
            }
        }
        .task(id: "\(workspacePath)|\(refreshToken.uuidString)") {
            await reloadRoot()
        }
        .task(id: "\(workspacePath)|\(refreshToken.uuidString)|\(trimmedQuery)") {
            await updateFilterResults()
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

    private func updateFilterResults() async {
        let query = trimmedQuery
        guard !query.isEmpty else {
            state.filteredEntries = []
            return
        }
        let root = workspacePath
        let matches = await Task.detached(priority: .userInitiated) {
            Self.searchMatches(in: root, query: query, limit: 200)
        }.value
        guard !Task.isCancelled else { return }
        state.filteredEntries = matches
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
            if isDir && skippedDirectories.contains(name) { continue }
            if name == ".git" || name == ".DS_Store" { continue }
            items.append(FileNodeItem(path: childURL.path, name: name, isDirectory: isDir))
        }

        return items.sorted { lhs, rhs in
            if lhs.isDirectory != rhs.isDirectory {
                return lhs.isDirectory && !rhs.isDirectory
            }
            return lhs.name.localizedStandardCompare(rhs.name) == .orderedAscending
        }
    }

    private nonisolated static func searchMatches(in rootPath: String, query: String, limit: Int) -> [FileNodeItem] {
        let lowerQuery = query.lowercased()
        let rootURL = URL(fileURLWithPath: rootPath)
        guard let enumerator = FileManager.default.enumerator(
            at: rootURL,
            includingPropertiesForKeys: [.isDirectoryKey, .nameKey],
            options: [.skipsPackageDescendants]
        ) else {
            return []
        }

        var results: [FileNodeItem] = []
        while let fileURL = enumerator.nextObject() as? URL {
            let name = fileURL.lastPathComponent
            let isDir = (try? fileURL.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) ?? false
            if isDir && skippedDirectories.contains(name) {
                enumerator.skipDescendants()
                continue
            }
            if name == ".git" || name == ".DS_Store" { continue }
            if !isDir && name.lowercased().contains(lowerQuery) {
                results.append(FileNodeItem(path: fileURL.path, name: name, isDirectory: false))
                if results.count >= limit { break }
            }
        }
        return results.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }
}

private struct FilteredFileResultRow: View {
    let item: FileNodeItem
    let workspaceRoot: String
    let isSelected: Bool
    @Binding var hoveredPath: String?
    let onSelectFile: (String) -> Void

    private var relativeParent: String {
        let parent = URL(fileURLWithPath: item.path).deletingLastPathComponent().path
        let prefix = workspaceRoot.hasSuffix("/") ? workspaceRoot : workspaceRoot + "/"
        if parent == workspaceRoot { return "" }
        if parent.hasPrefix(prefix) { return String(parent.dropFirst(prefix.count)) }
        return URL(fileURLWithPath: parent).lastPathComponent
    }

    var body: some View {
        let isHovered = hoveredPath == item.path
        let icon = fileRowIconInfo(for: item.name)
        Button {
            onSelectFile(item.path)
        } label: {
            HStack(spacing: 6) {
                Image(systemName: icon.symbol)
                    .font(.system(size: 11.5))
                    .foregroundStyle(icon.color)
                    .frame(width: 14)
                VStack(alignment: .leading, spacing: 1) {
                    Text(item.name)
                        .font(.system(size: 12, weight: isSelected ? .medium : .regular))
                        .foregroundStyle(isSelected ? HarnessTheme.primaryText : HarnessTheme.secondaryText)
                        .lineLimit(1)
                        .truncationMode(.middle)
                    if !relativeParent.isEmpty {
                        Text(relativeParent)
                            .font(.system(size: 10))
                            .foregroundStyle(HarnessTheme.tertiaryText)
                            .lineLimit(1)
                            .truncationMode(.head)
                    }
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 4.5)
            .background(
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .fill(
                        isSelected
                            ? HarnessTheme.selectedRowFill
                            : (isHovered ? HarnessTheme.hoverRowFill : Color.clear)
                    )
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(HarnessNoPressFeedbackButtonStyle())
        .onHover { hovering in hoveredPath = hovering ? item.path : nil }
    }
}

private struct FileTreeRow: View {
    let item: FileNodeItem
    let depth: Int
    let selectedPath: String?
    @Binding var hoveredPath: String?
    let expandedPaths: Set<String>
    let childrenByPath: [String: [FileNodeItem]]
    let onToggleDirectory: (FileNodeItem) -> Void
    let onSelectFile: (String) -> Void

    var body: some View {
        let isSelected = !item.isDirectory && selectedPath == item.path
        let isHovered = hoveredPath == item.path

        Group {
            if item.isDirectory {
                let isExpanded = expandedPaths.contains(item.path)
                let parentName = URL(fileURLWithPath: item.path).deletingLastPathComponent().lastPathComponent
                Button {
                    withAnimation(.easeInOut(duration: 0.12)) {
                        onToggleDirectory(item)
                    }
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: isExpanded ? "chevron.down" : "chevron.right")
                            .font(.system(size: 8.5, weight: .semibold))
                            .foregroundStyle(HarnessTheme.tertiaryText)
                            .frame(width: 10)
                        MaterialFolderIcon(
                            isOpen: isExpanded,
                            size: 16,
                            folderName: item.name,
                            parentFolderName: parentName,
                            useSemanticColor: true
                        )
                        Text(item.name)
                            .font(.system(size: 12))
                            .foregroundStyle(HarnessTheme.primaryText)
                            .lineLimit(1)
                            .truncationMode(.middle)
                        Spacer(minLength: 0)
                    }
                    .padding(.leading, CGFloat(depth) * 12 + 6)
                    .padding(.trailing, 8)
                    .padding(.vertical, 4.5)
                    .background(
                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .fill(isHovered ? HarnessTheme.hoverRowFill : Color.clear)
                    )
                    .contentShape(Rectangle())
                }
                .buttonStyle(HarnessNoPressFeedbackButtonStyle())
                .onHover { hovering in hoveredPath = hovering ? item.path : nil }

                if isExpanded {
                    if let kids = childrenByPath[item.path] {
                        ForEach(kids) { kid in
                            FileTreeRow(
                                item: kid,
                                depth: depth + 1,
                                selectedPath: selectedPath,
                                hoveredPath: $hoveredPath,
                                expandedPaths: expandedPaths,
                                childrenByPath: childrenByPath,
                                onToggleDirectory: onToggleDirectory,
                                onSelectFile: onSelectFile
                            )
                        }
                    } else {
                        Text("加载中…")
                            .font(.system(size: 11))
                            .foregroundStyle(HarnessTheme.tertiaryText)
                            .padding(.leading, CGFloat(depth + 1) * 12 + 22)
                            .padding(.vertical, 3)
                    }
                }
            } else {
                let icon = fileRowIconInfo(for: item.name)
                Button {
                    onSelectFile(item.path)
                } label: {
                    HStack(spacing: 6) {
                        Spacer().frame(width: 10)
                        Image(systemName: icon.symbol)
                            .font(.system(size: 11.5))
                            .foregroundStyle(icon.color)
                        Text(item.name)
                            .font(.system(size: 12, weight: isSelected ? .medium : .regular))
                            .foregroundStyle(isSelected ? HarnessTheme.primaryText : HarnessTheme.secondaryText)
                            .lineLimit(1)
                            .truncationMode(.middle)
                        Spacer(minLength: 0)
                    }
                    .padding(.leading, CGFloat(depth) * 12 + 6)
                    .padding(.trailing, 8)
                    .padding(.vertical, 4.5)
                    .background(
                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .fill(
                                isSelected
                                    ? HarnessTheme.selectedRowFill
                                    : (isHovered ? HarnessTheme.hoverRowFill : Color.clear)
                            )
                    )
                    .contentShape(Rectangle())
                }
                .buttonStyle(HarnessNoPressFeedbackButtonStyle())
                .onHover { hovering in hoveredPath = hovering ? item.path : nil }
            }
        }
    }
}

private func fileRowIconInfo(for fileName: String) -> (symbol: String, color: Color) {
    let ext = (fileName as NSString).pathExtension.lowercased()
    switch ext {
    case "swift": return ("swift", Color.orange.opacity(0.85))
    case "md", "markdown": return ("doc.richtext", Color.blue.opacity(0.75))
    case "json", "plist", "yml", "yaml": return ("curlybraces", Color.yellow.opacity(0.8))
    case "sh", "zsh", "py": return ("terminal", HarnessTheme.mintAccent)
    default: return ("doc.text", HarnessTheme.secondaryText)
    }
}
