import SwiftUI

public struct FileEditorView: View {
    @Bindable var viewModel: AppViewModel
    let onClose: (() -> Void)?

    public init(viewModel: AppViewModel, onClose: (() -> Void)? = nil) {
        self.viewModel = viewModel
        self.onClose = onClose
    }

    private var selectedIndex: Int? {
        guard let id = viewModel.selectedFileTabID else { return nil }
        return viewModel.openFileTabs.firstIndex { $0.id == id }
    }

    public var body: some View {
        VStack(spacing: 0) {
            // Compact tab strip + close panel button
            HStack(spacing: 0) {
                if viewModel.openFileTabs.isEmpty {
                    HStack(spacing: 6) {
                        Image(systemName: "doc.text")
                            .font(.system(size: 12))
                            .foregroundStyle(.secondary)
                        Text("文件编辑器")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(.secondary)
                    }
                    .padding(.horizontal, 12)
                    Spacer()
                } else {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 4) {
                            ForEach(viewModel.openFileTabs) { tab in
                                let isSelected = tab.id == viewModel.selectedFileTabID
                                HStack(spacing: 6) {
                                    if tab.isDirty {
                                        Circle()
                                            .fill(HarnessTheme.statusWarning)
                                            .frame(width: 6, height: 6)
                                    }
                                    Text(tab.title)
                                        .font(.system(size: 11.5, weight: isSelected ? .semibold : .regular))
                                        .foregroundStyle(isSelected ? .primary : .secondary)
                                        .lineLimit(1)
                                    Button {
                                        viewModel.closeFileTab(id: tab.id)
                                    } label: {
                                        Image(systemName: "xmark")
                                            .font(.system(size: 8.5, weight: .bold))
                                            .foregroundStyle(.tertiary)
                                    }
                                    .buttonStyle(.plain)
                                }
                                .padding(.horizontal, 9)
                                .padding(.vertical, 5)
                                .background(
                                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                                        .fill(isSelected ? HarnessTheme.selectedRowFill : Color.clear)
                                )
                                .onTapGesture { viewModel.selectedFileTabID = tab.id }
                            }
                        }
                        .padding(.horizontal, 8)
                    }
                }

                if let onClose {
                    Button(action: onClose) {
                        Image(systemName: "xmark")
                            .font(.system(size: 11, weight: .medium))
                    }
                    .buttonStyle(HarnessIconToggleStyle())
                    .padding(.trailing, 6)
                    .help("关闭编辑器面板")
                }
            }
            .frame(height: 36)
            .background(HarnessTheme.sidebarBackground)

            Rectangle().fill(HarnessTheme.hairlineBorder).frame(height: 1)

            if let idx = selectedIndex {
                let tab = viewModel.openFileTabs[idx]
                HStack(spacing: 10) {
                    Text(tab.path)
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundStyle(.tertiary)
                        .lineLimit(1)
                        .truncationMode(.middle)

                    Spacer()

                    if tab.blockedReason == nil {
                        let lines = tab.content.split(separator: "\n", omittingEmptySubsequences: false).count
                        Text("\(lines) 行")
                            .font(.system(size: 11, design: .monospaced))
                            .foregroundStyle(.tertiary)

                        Button {
                            viewModel.saveSelectedFileTab()
                        } label: {
                            Text(tab.isDirty ? "保存 ⌘S" : "已保存")
                        }
                        .buttonStyle(HarnessSecondaryButtonStyle(compact: true))
                        .disabled(!tab.isDirty)
                        .opacity(tab.isDirty ? 1.0 : 0.55)
                    }
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .background(HarnessTheme.elevatedSurface.opacity(0.6))

                Rectangle().fill(HarnessTheme.hairlineBorder).frame(height: 1)

                if let blocked = tab.blockedReason {
                    VStack(spacing: 10) {
                        Image(systemName: "exclamationmark.triangle")
                            .font(.system(size: 24))
                            .foregroundStyle(HarnessTheme.statusWarning)
                        Text("文件不可编辑")
                            .font(.system(size: 14, weight: .semibold))
                        Text(blocked)
                            .font(.system(size: 12))
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                    }
                    .padding(24)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(HarnessTheme.codeBlockBackground)
                } else {
                    TextEditor(text: $viewModel.openFileTabs[idx].content)
                        .font(.system(size: 12.5, design: .monospaced))
                        .lineSpacing(3.5)
                        .scrollContentBackground(.hidden)
                        .padding(10)
                        .background(HarnessTheme.codeBlockBackground)
                }
            } else {
                VStack(spacing: 10) {
                    Image(systemName: "doc.text")
                        .font(.system(size: 26))
                        .foregroundStyle(.tertiary)
                    Text("尚未打开文件")
                        .font(.system(size: 13.5, weight: .medium))
                        .foregroundStyle(.secondary)
                    Text("展开左侧边栏中的「项目文件」并点击任意代码或文档即可查看与编辑。")
                        .font(.system(size: 12))
                        .foregroundStyle(.tertiary)
                        .multilineTextAlignment(.center)
                        .frame(maxWidth: 260)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(HarnessTheme.canvasBackground)
            }
        }
    }
}
