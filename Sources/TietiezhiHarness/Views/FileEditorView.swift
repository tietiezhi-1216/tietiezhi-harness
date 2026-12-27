import SwiftUI

public struct FileEditorView: View {
    @Bindable var viewModel: AppViewModel
    @Environment(\.colorScheme) private var colorScheme

    public init(viewModel: AppViewModel) {
        self.viewModel = viewModel
    }

    private var selectedIndex: Int? {
        guard let id = viewModel.selectedFileTabID else { return nil }
        return viewModel.openFileTabs.firstIndex { $0.id == id }
    }

    public var body: some View {
        VStack(spacing: 0) {
            if !viewModel.openFileTabs.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 4) {
                        ForEach(viewModel.openFileTabs) { tab in
                            let isSelected = tab.id == viewModel.selectedFileTabID
                            HStack(spacing: 6) {
                                if tab.isDirty {
                                    Circle()
                                        .fill(HarnessTheme.statusWarning)
                                        .frame(width: 5.5, height: 5.5)
                                }
                                Text(tab.title)
                                    .font(.system(size: 11.5, weight: isSelected ? .semibold : .regular))
                                    .foregroundStyle(isSelected ? HarnessTheme.primaryText : HarnessTheme.secondaryText)
                                    .lineLimit(1)
                                Button {
                                    viewModel.closeFileTab(id: tab.id)
                                } label: {
                                    Image(systemName: "xmark")
                                        .font(.system(size: 8.5, weight: .bold))
                                        .foregroundStyle(HarnessTheme.tertiaryText)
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
                .frame(height: 34)
                .background(HarnessTheme.canvasBackground)
            }

            if let idx = selectedIndex {
                let tab = viewModel.openFileTabs[idx]
                HStack(spacing: 8) {
                    Text(tab.path)
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundStyle(HarnessTheme.tertiaryText)
                        .lineLimit(1)
                        .truncationMode(.middle)

                    Spacer()

                    if tab.blockedReason == nil {
                        let lang = SyntaxHighlighter.languageDisplayName(for: tab.path)
                        let lines = tab.content.split(separator: "\n", omittingEmptySubsequences: false).count

                        Text(lang)
                            .font(.system(size: 10.5, weight: .medium, design: .monospaced))
                            .foregroundStyle(HarnessTheme.mintAccent)

                        Text("\(lines) 行")
                            .font(.system(size: 11, design: .monospaced))
                            .foregroundStyle(HarnessTheme.tertiaryText)

                        Button {
                            viewModel.saveSelectedFileTab()
                        } label: {
                            Text(tab.isDirty ? "保存 ⌘S" : "已保存")
                        }
                        .buttonStyle(HarnessSecondaryButtonStyle(compact: true))
                        .disabled(!tab.isDirty)
                        .opacity(tab.isDirty ? 1.0 : 0.5)
                    }
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .background(HarnessTheme.subtleSurface.opacity(0.45))

                if let blocked = tab.blockedReason {
                    VStack(spacing: 10) {
                        Image(systemName: "exclamationmark.triangle")
                            .font(.system(size: 24))
                            .foregroundStyle(HarnessTheme.statusWarning)
                        Text("文件不可编辑")
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(HarnessTheme.primaryText)
                        Text(blocked)
                            .font(.system(size: 12))
                            .foregroundStyle(HarnessTheme.secondaryText)
                            .multilineTextAlignment(.center)
                    }
                    .padding(24)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(HarnessTheme.codeBlockBackground)
                } else {
                    CodeEditorTextView(
                        text: $viewModel.openFileTabs[idx].content,
                        filePath: tab.path,
                        isDark: colorScheme == .dark,
                        onSave: { viewModel.saveSelectedFileTab() }
                    )
                    .frame(minWidth: 0, maxWidth: .infinity, maxHeight: .infinity)
                    .clipped()
                }
            } else {
                VStack(spacing: 8) {
                    Image(systemName: "doc.text")
                        .font(.system(size: 24))
                        .foregroundStyle(HarnessTheme.tertiaryText)
                    Text("从右侧目录树点击任意文件即可查看与编辑")
                        .font(.system(size: 12))
                        .foregroundStyle(HarnessTheme.secondaryText)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(HarnessTheme.codeBlockBackground)
            }
        }
        .frame(minWidth: 0, maxWidth: .infinity, maxHeight: .infinity)
        .background(HarnessTheme.canvasBackground)
        .clipped()
    }
}
