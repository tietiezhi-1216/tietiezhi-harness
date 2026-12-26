import SwiftUI

public struct FileEditorView: View {
    @Bindable var viewModel: AppViewModel

    public init(viewModel: AppViewModel) {
        self.viewModel = viewModel
    }

    private var selectedIndex: Int? {
        guard let id = viewModel.selectedFileTabID else { return nil }
        return viewModel.openFileTabs.firstIndex { $0.id == id }
    }

    public var body: some View {
        VStack(spacing: 0) {
            if viewModel.openFileTabs.isEmpty {
                ContentUnavailableView(
                    "未打开文件",
                    systemImage: "doc.text",
                    description: Text("请在左侧“文件”侧边栏点击工作区文件进行查看与编辑。")
                )
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                // Tab bar
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 4) {
                        ForEach(viewModel.openFileTabs) { tab in
                            let isSelected = tab.id == viewModel.selectedFileTabID
                            HStack(spacing: 6) {
                                if tab.isDirty {
                                    Circle()
                                        .fill(Color.orange)
                                        .frame(width: 6, height: 6)
                                }
                                Text(tab.title)
                                    .font(.caption.weight(isSelected ? .semibold : .regular))
                                    .lineLimit(1)
                                Button {
                                    viewModel.closeFileTab(id: tab.id)
                                } label: {
                                    Image(systemName: "xmark")
                                        .font(.system(size: 9, weight: .bold))
                                        .foregroundStyle(.secondary)
                                }
                                .buttonStyle(.plain)
                            }
                            .padding(.horizontal, 10)
                            .padding(.vertical, 6)
                            .background(
                                RoundedRectangle(cornerRadius: 6, style: .continuous)
                                    .fill(isSelected ? Color.accentColor.opacity(0.14) : Color.secondary.opacity(0.06))
                            )
                            .onTapGesture {
                                viewModel.selectedFileTabID = tab.id
                            }
                        }
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                }
                .background(Color(nsColor: .windowBackgroundColor))

                Divider()

                if let idx = selectedIndex {
                    let tab = viewModel.openFileTabs[idx]
                    // Status & actions bar
                    HStack(spacing: 10) {
                        Text(tab.path)
                            .font(.system(size: 11, design: .monospaced))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .truncationMode(.middle)

                        Spacer()

                        if tab.blockedReason == nil {
                            let lines = tab.content.split(separator: "\n", omittingEmptySubsequences: false).count
                            Text("\(lines) 行 · \(tab.content.count) 字符")
                                .font(.caption)
                                .foregroundStyle(.secondary)

                            Button {
                                viewModel.saveSelectedFileTab()
                            } label: {
                                Label(tab.isDirty ? "保存 (⌘S)" : "已保存", systemImage: "square.and.arrow.down")
                                    .font(.caption)
                            }
                            .buttonStyle(.borderedProminent)
                            .controlSize(.small)
                            .disabled(!tab.isDirty)
                        }
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
                    .background(Color.secondary.opacity(0.04))

                    Divider()

                    if let blocked = tab.blockedReason {
                        ContentUnavailableView(
                            "文件不可编辑",
                            systemImage: "exclamationmark.triangle",
                            description: Text(blocked)
                        )
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                    } else {
                        TextEditor(text: $viewModel.openFileTabs[idx].content)
                            .font(.system(size: 12.5, design: .monospaced))
                            .scrollContentBackground(.hidden)
                            .padding(8)
                            .background(Color(nsColor: .textBackgroundColor))
                    }
                }
            }
        }
    }
}
