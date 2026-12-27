import AppKit
import SwiftUI

@MainActor
final class CreateProjectDraftState: ObservableObject {
    @Published var projectName: String
    @Published var selectedPaths: [String]
    @Published var isAddHovered = false

    init(projectName: String = "", selectedPaths: [String] = []) {
        self.projectName = projectName
        self.selectedPaths = selectedPaths
    }
}

/// Unified Antigravity-style "创建项目" modal:
/// Add 1 folder for a single-folder project, or keep clicking "+ 添加文件夹" to build a multi-folder workspace.
struct CreateProjectSheetView: View {
    @Bindable var viewModel: AppViewModel
    @StateObject private var draft: CreateProjectDraftState
    let onDismiss: () -> Void

    init(
        viewModel: AppViewModel,
        initialPaths: [String] = [],
        onDismiss: @escaping () -> Void
    ) {
        self.viewModel = viewModel
        self._draft = StateObject(wrappedValue: CreateProjectDraftState(selectedPaths: initialPaths))
        self.onDismiss = onDismiss
    }

    private var inferredName: String {
        guard let first = draft.selectedPaths.first else { return "" }
        return URL(fileURLWithPath: first).lastPathComponent
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            // Header
            HStack {
                Text("创建项目")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(.primary)
                Spacer()
                Button(action: onDismiss) {
                    Image(systemName: "xmark")
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle(.secondary)
                        .frame(width: 24, height: 24)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }

            // Folder selection section (unified single + multi-folder flow)
            VStack(alignment: .leading, spacing: 10) {
                Text("选择文件夹")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(.secondary)

                if !draft.selectedPaths.isEmpty {
                    VStack(spacing: 4) {
                        ForEach(draft.selectedPaths, id: \.self) { path in
                            HStack(spacing: 8) {
                                Image(systemName: "folder")
                                    .font(.system(size: 12))
                                    .foregroundStyle(.secondary)
                                    .frame(width: 16)
                                VStack(alignment: .leading, spacing: 1) {
                                    Text(URL(fileURLWithPath: path).lastPathComponent)
                                        .font(.system(size: 12.5, weight: .medium))
                                        .foregroundStyle(.primary)
                                        .lineLimit(1)
                                    Text(path)
                                        .font(.system(size: 10.5))
                                        .foregroundStyle(.tertiary)
                                        .lineLimit(1)
                                        .truncationMode(.middle)
                                }
                                Spacer(minLength: 6)
                                Button {
                                    draft.selectedPaths.removeAll { $0 == path }
                                } label: {
                                    Image(systemName: "xmark")
                                        .font(.system(size: 10, weight: .medium))
                                        .foregroundStyle(.tertiary)
                                        .frame(width: 20, height: 20)
                                }
                                .buttonStyle(.plain)
                                .help("移除文件夹")
                            }
                            .padding(.horizontal, 10)
                            .padding(.vertical, 7)
                            .background(
                                RoundedRectangle(cornerRadius: 7, style: .continuous)
                                    .fill(HarnessTheme.subtleSurface)
                            )
                        }
                    }
                }

                Button {
                    pickFolders()
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "plus")
                            .font(.system(size: 12, weight: .medium))
                        Text("添加文件夹")
                            .font(.system(size: 13, weight: .medium))
                    }
                    .foregroundStyle(.primary)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 10)
                    .background(
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .fill(draft.isAddHovered ? HarnessTheme.selectedRowFill : HarnessTheme.subtleSurface)
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .strokeBorder(HarnessTheme.hairlineBorder, lineWidth: 0.8)
                    )
                }
                .buttonStyle(.plain)
                .onHover { hovering in draft.isAddHovered = hovering }
            }

            // Optional custom name (shown cleanly once folders exist)
            if !draft.selectedPaths.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    Text("项目名称（可选）")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(.secondary)
                    TextField(inferredName, text: $draft.projectName)
                        .textFieldStyle(.plain)
                        .font(.system(size: 12.5))
                        .padding(.horizontal, 10)
                        .padding(.vertical, 7)
                        .background(HarnessTheme.subtleSurface, in: RoundedRectangle(cornerRadius: 7))
                        .overlay(
                            RoundedRectangle(cornerRadius: 7)
                                .strokeBorder(HarnessTheme.hairlineBorder, lineWidth: 0.8)
                        )
                }
            }

            // Footer Actions
            HStack(spacing: 8) {
                Spacer()
                Button("取消", action: onDismiss)
                    .buttonStyle(HarnessSecondaryButtonStyle())

                Button("创建") {
                    let trimmed = draft.projectName.trimmingCharacters(in: .whitespacesAndNewlines)
                    viewModel.createProject(
                        name: trimmed.isEmpty ? nil : trimmed,
                        rootPaths: draft.selectedPaths
                    )
                    onDismiss()
                }
                .buttonStyle(HarnessPrimaryButtonStyle())
                .disabled(draft.selectedPaths.isEmpty)
            }
            .padding(.top, 2)
        }
        .padding(20)
        .frame(width: 430)
        .background(HarnessTheme.canvasBackground)
    }

    private func pickFolders() {
        let panel = NSOpenPanel()
        panel.title = "选择项目文件夹"
        panel.prompt = "添加文件夹"
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = true
        panel.canCreateDirectories = true
        panel.directoryURL = URL(fileURLWithPath: viewModel.workspacePath)
        guard panel.runModal() == .OK else { return }
        let merged = SidebarProject.normalizePaths(draft.selectedPaths + panel.urls.map(\.path))
        draft.selectedPaths = merged
    }
}
