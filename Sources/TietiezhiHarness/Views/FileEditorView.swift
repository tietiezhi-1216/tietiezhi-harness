import SwiftUI

public struct FileEditorView: View {
    @Bindable var viewModel: AppViewModel
    @Environment(\.colorScheme) private var colorScheme

    @StateObject private var selectionState = LocalState<EditorSelectionSnapshot?>(nil)
    @StateObject private var commentingSnapshot = LocalState<EditorSelectionSnapshot?>(nil)
    @StateObject private var commentDraft = LocalState<String>("")
    @StateObject private var isAnnotationsPopoverOpen = LocalState<Bool>(false)
    @FocusState private var isCommentFieldFocused: Bool

    public init(viewModel: AppViewModel) {
        self.viewModel = viewModel
    }

    private var selectedIndex: Int? {
        guard let id = viewModel.selectedFileTabID else { return nil }
        return viewModel.openFileTabs.firstIndex { $0.id == id }
    }

    private func annotatedLineSet(for tab: OpenFileTab) -> Set<Int> {
        var lines = Set<Int>()
        for ann in tab.annotations {
            for line in ann.startLine...ann.endLine {
                lines.insert(line)
            }
        }
        return lines
    }

    public var body: some View {
        VStack(spacing: 0) {
            if let idx = selectedIndex {
                let tab = viewModel.openFileTabs[idx]
                breadcrumbBar(tab: tab)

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
                    GeometryReader { geo in
                        ZStack(alignment: .topTrailing) {
                            CodeEditorTextView(
                                text: $viewModel.openFileTabs[idx].content,
                                filePath: tab.path,
                                isDark: colorScheme == .dark,
                                annotatedLines: annotatedLineSet(for: tab),
                                onSave: { viewModel.saveSelectedFileTab() },
                                onSelectionChange: { snapshot in
                                    selectionState.value = snapshot
                                },
                                onRequestQuote: { snapshot in
                                    viewModel.insertEditorQuoteIntoDraft(
                                        filePath: tab.path,
                                        startLine: snapshot.startLine,
                                        endLine: snapshot.endLine,
                                        selectedText: snapshot.selectedText
                                    )
                                },
                                onRequestComment: { snapshot in
                                    openCommentComposer(for: snapshot)
                                }
                            )
                            .frame(minWidth: 0, maxWidth: .infinity, maxHeight: .infinity)
                            .clipped()

                            if let sel = selectionState.value, commentingSnapshot.value == nil {
                                let clampedY = max(10, min(max(10, geo.size.height - 44), sel.anchorY - 36))
                                floatingSelectionActionBar(tab: tab, selection: sel)
                                    .padding(.trailing, 14)
                                    .padding(.top, clampedY)
                                    .transition(.opacity)
                            }

                            if let targetSel = commentingSnapshot.value {
                                let clampedY = max(10, min(max(10, geo.size.height - 150), targetSel.anchorY + 8))
                                floatingCommentCard(tab: tab, selection: targetSel)
                                    .padding(.trailing, 14)
                                    .padding(.top, clampedY)
                                    .transition(.opacity.combined(with: .scale(scale: 0.98, anchor: .topTrailing)))
                            }
                        }
                    }
                    .frame(minWidth: 0, maxWidth: .infinity, maxHeight: .infinity)
                    .clipped()
                }
            } else {
                VStack(spacing: 8) {
                    Image(systemName: "doc.text")
                        .font(.system(size: 24))
                        .foregroundStyle(HarnessTheme.tertiaryText)
                    Text("从右侧目录树点击任意文件即可查看、编辑与批注")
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
        .onChange(of: viewModel.selectedFileTabID) { _, _ in
            selectionState.value = nil
            commentingSnapshot.value = nil
            commentDraft.value = ""
            isAnnotationsPopoverOpen.value = false
        }
    }

    private func breadcrumbBar(tab: OpenFileTab) -> some View {
        let relPath = viewModel.relativeWorkspacePath(for: tab.path)
        return HStack(spacing: 8) {
            HStack(spacing: 4) {
                Text(viewModel.activeWorkspaceDisplayName)
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(HarnessTheme.tertiaryText)
                    .lineLimit(1)
                Image(systemName: "chevron.right")
                    .font(.system(size: 8.5, weight: .semibold))
                    .foregroundStyle(HarnessTheme.tertiaryText.opacity(0.7))
                Text(relPath)
                    .font(.system(size: 11.5, design: .monospaced))
                    .foregroundStyle(HarnessTheme.secondaryText)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
            .help(tab.path)

            Spacer(minLength: 8)

            if tab.blockedReason == nil {
                if !tab.annotations.isEmpty {
                    Button {
                        isAnnotationsPopoverOpen.value.toggle()
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: "text.bubble.fill")
                                .font(.system(size: 10))
                            Text("\(tab.annotations.count)")
                                .font(.system(size: 10.5, weight: .semibold, design: .monospaced))
                        }
                        .foregroundStyle(HarnessTheme.mintAccent)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 3)
                        .background(
                            Capsule(style: .continuous)
                                .fill(HarnessTheme.mintAccent.opacity(0.14))
                        )
                    }
                    .buttonStyle(HarnessNoPressFeedbackButtonStyle())
                    .help("查看此文件的批注列表")
                    .popover(isPresented: $isAnnotationsPopoverOpen.value, arrowEdge: .bottom) {
                        annotationsListPopover(tab: tab)
                    }
                }

                let lang = SyntaxHighlighter.languageDisplayName(for: tab.path)
                let lines = tab.content.split(separator: "\n", omittingEmptySubsequences: false).count

                Text(lang)
                    .font(.system(size: 10.5, weight: .medium, design: .monospaced))
                    .foregroundStyle(HarnessTheme.mintAccent)

                Text("\(lines) 行")
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundStyle(HarnessTheme.tertiaryText)

                Button {
                    viewModel.reloadFileTab(id: tab.id)
                } label: {
                    Image(systemName: "arrow.clockwise")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(HarnessTheme.secondaryText)
                        .frame(width: 24, height: 24)
                        .contentShape(Rectangle())
                }
                .buttonStyle(HarnessNoPressFeedbackButtonStyle())
                .help("从磁盘重新加载文件")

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
        .padding(.vertical, 5)
        .background(HarnessTheme.subtleSurface.opacity(0.45))
    }

    private func floatingSelectionActionBar(tab: OpenFileTab, selection: EditorSelectionSnapshot) -> some View {
        HStack(spacing: 4) {
            Text(selection.lineLabel)
                .font(.system(size: 10.5, weight: .medium, design: .monospaced))
                .foregroundStyle(HarnessTheme.tertiaryText)
                .padding(.leading, 6)
                .padding(.trailing, 2)

            Button {
                viewModel.insertEditorQuoteIntoDraft(
                    filePath: tab.path,
                    startLine: selection.startLine,
                    endLine: selection.endLine,
                    selectedText: selection.selectedText
                )
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: "quote.opening")
                        .font(.system(size: 10.5, weight: .semibold))
                    Text("引用")
                        .font(.system(size: 11.5, weight: .medium))
                }
                .foregroundStyle(HarnessTheme.primaryText)
                .padding(.horizontal, 8)
                .padding(.vertical, 4.5)
                .background(
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .fill(HarnessTheme.selectedRowFill)
                )
            }
            .buttonStyle(HarnessNoPressFeedbackButtonStyle())
            .help("引用选中代码并直接插入对话")

            Button {
                openCommentComposer(for: selection)
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: "text.bubble")
                        .font(.system(size: 10.5, weight: .semibold))
                    Text("评论")
                        .font(.system(size: 11.5, weight: .medium))
                }
                .foregroundStyle(HarnessTheme.mintAccent)
                .padding(.horizontal, 8)
                .padding(.vertical, 4.5)
                .background(
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .fill(HarnessTheme.mintAccent.opacity(0.14))
                )
            }
            .buttonStyle(HarnessNoPressFeedbackButtonStyle())
            .help("添加批注并直接插入对话")
        }
        .padding(4)
        .background(
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .fill(HarnessTheme.subtleSurface)
                .shadow(color: Color.black.opacity(0.28), radius: 10, y: 4)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .strokeBorder(HarnessTheme.strongBorder, lineWidth: 0.8)
        )
    }

    private func floatingCommentCard(tab: OpenFileTab, selection: EditorSelectionSnapshot) -> some View {
        let previewLine = selection.selectedText
            .split(separator: "\n", maxSplits: 1, omittingEmptySubsequences: true)
            .first
            .map(String.init) ?? ""

        return VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Image(systemName: "text.bubble.fill")
                    .font(.system(size: 11))
                    .foregroundStyle(HarnessTheme.mintAccent)
                Text("批注 \(tab.title) · \(selection.lineLabel)")
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(HarnessTheme.primaryText)
                    .lineLimit(1)
                Spacer()
                Button {
                    dismissCommentComposer()
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 9.5, weight: .semibold))
                        .foregroundStyle(HarnessTheme.tertiaryText)
                        .frame(width: 20, height: 20)
                }
                .buttonStyle(HarnessNoPressFeedbackButtonStyle())
                .keyboardShortcut(.escape, modifiers: [])
            }

            if !previewLine.isEmpty {
                Text(previewLine)
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundStyle(HarnessTheme.secondaryText)
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 5)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(
                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .fill(HarnessTheme.codeBlockBackground)
                    )
            }

            TextField("输入评论或修改建议，回车直接插入对话…", text: $commentDraft.value)
                .textFieldStyle(.plain)
                .font(.system(size: 12))
                .focused($isCommentFieldFocused)
                .padding(.horizontal, 9)
                .padding(.vertical, 7)
                .background(
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .fill(HarnessTheme.canvasBackground)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .strokeBorder(HarnessTheme.hairlineBorder, lineWidth: 0.8)
                )
                .onSubmit {
                    submitComment(tabID: tab.id, selection: selection)
                }

            HStack(spacing: 8) {
                Spacer()
                Button("取消") {
                    dismissCommentComposer()
                }
                .buttonStyle(HarnessSecondaryButtonStyle(compact: true))

                Button("插入对话") {
                    submitComment(tabID: tab.id, selection: selection)
                }
                .buttonStyle(HarnessPrimaryButtonStyle(compact: true))
                .disabled(commentDraft.value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
        .padding(12)
        .frame(width: 316)
        .background(
            RoundedRectangle(cornerRadius: 11, style: .continuous)
                .fill(HarnessTheme.subtleSurface)
                .shadow(color: Color.black.opacity(0.32), radius: 14, y: 6)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 11, style: .continuous)
                .strokeBorder(HarnessTheme.strongBorder, lineWidth: 0.9)
        )
    }

    private func annotationsListPopover(tab: OpenFileTab) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("文件批注（\(tab.annotations.count)）")
                    .font(.system(size: 12.5, weight: .semibold))
                Spacer()
            }

            ScrollView {
                VStack(alignment: .leading, spacing: 8) {
                    ForEach(tab.annotations) { ann in
                        VStack(alignment: .leading, spacing: 6) {
                            HStack(spacing: 6) {
                                Text(ann.lineLabel)
                                    .font(.system(size: 10.5, weight: .semibold, design: .monospaced))
                                    .foregroundStyle(HarnessTheme.mintAccent)
                                Spacer()
                                Button {
                                    viewModel.reinsertEditorAnnotationIntoDraft(ann)
                                    isAnnotationsPopoverOpen.value = false
                                } label: {
                                    Text("插入对话")
                                        .font(.system(size: 10.5, weight: .medium))
                                        .foregroundStyle(HarnessTheme.secondaryText)
                                }
                                .buttonStyle(HarnessNoPressFeedbackButtonStyle())

                                Button {
                                    viewModel.removeEditorAnnotation(tabID: tab.id, annotationID: ann.id)
                                    if tab.annotations.count <= 1 {
                                        isAnnotationsPopoverOpen.value = false
                                    }
                                } label: {
                                    Image(systemName: "trash")
                                        .font(.system(size: 10.5))
                                        .foregroundStyle(HarnessTheme.tertiaryText)
                                }
                                .buttonStyle(HarnessNoPressFeedbackButtonStyle())
                            }

                            Text(ann.comment)
                                .font(.system(size: 12))
                                .foregroundStyle(HarnessTheme.primaryText)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        .padding(10)
                        .background(
                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .fill(HarnessTheme.subtleSurface)
                        )
                    }
                }
            }
            .frame(maxHeight: 260)
        }
        .padding(14)
        .frame(width: 300)
        .background(HarnessTheme.canvasBackground)
    }

    private func openCommentComposer(for snapshot: EditorSelectionSnapshot) {
        commentingSnapshot.value = snapshot
        commentDraft.value = ""
        DispatchQueue.main.async {
            isCommentFieldFocused = true
        }
    }

    private func dismissCommentComposer() {
        commentingSnapshot.value = nil
        commentDraft.value = ""
        isCommentFieldFocused = false
    }

    private func submitComment(tabID: UUID, selection: EditorSelectionSnapshot) {
        let text = commentDraft.value.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        viewModel.addEditorCommentAnnotation(tabID: tabID, selection: selection, comment: text)
        dismissCommentComposer()
    }
}
