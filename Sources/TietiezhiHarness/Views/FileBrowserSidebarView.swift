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
    @Published var hoveredPath: String?
    @Published var isLoading = false
}

/// Clean embeddable project folder tree designed to expand directly inside the unified left sidebar.
public struct FileBrowserSidebarView: View {
    public let workspacePath: String
    public var selectedPath: String?
    public let onSelectFile: (String) -> Void

    @StateObject private var state = FileBrowserState()

    nonisolated private static let skippedDirectories: Set<String> = [
        ".git", ".build", "node_modules", ".worktrees", "DerivedData", ".swiftpm"
    ]

    public init(workspacePath: String, selectedPath: String? = nil, onSelectFile: @escaping (String) -> Void) {
        self.workspacePath = workspacePath
        self.selectedPath = selectedPath
        self.onSelectFile = onSelectFile
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 1) {
            if state.isLoading && state.rootEntries.isEmpty {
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
                Button {
                    onSelectFile(item.path)
                } label: {
                    HStack(spacing: 6) {
                        Spacer().frame(width: 10)
                        Image(systemName: iconInfo(for: item.name).symbol)
                            .font(.system(size: 11.5))
                            .foregroundStyle(iconInfo(for: item.name).color)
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

    private func iconInfo(for fileName: String) -> (symbol: String, color: Color) {
        let ext = (fileName as NSString).pathExtension.lowercased()
        switch ext {
        case "swift": return ("swift", Color.orange.opacity(0.85))
        case "md", "markdown": return ("doc.richtext", Color.blue.opacity(0.75))
        case "json", "plist", "yml", "yaml": return ("curlybraces", Color.yellow.opacity(0.8))
        case "sh", "zsh", "py": return ("terminal", HarnessTheme.mintAccent)
        default: return ("doc.text", HarnessTheme.secondaryText)
        }
    }
}
