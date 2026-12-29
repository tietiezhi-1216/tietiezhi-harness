import Foundation
import TietiezhiHarnessCore

/// Right workspace editor tabs, disk reload, browser tab switching, and Antigravity-style
/// Quote (`引用`) & Comment (`批注`) injection directly into the active conversation draft.
@MainActor
extension AppViewModel {
    private static let editorReloadMaxBytes = 1_048_576

    public func relativeWorkspacePath(for filePath: String) -> String {
        let standardizedFile = SidebarProject.standardize(filePath)
        var roots: [String] = []
        if let project = activeProject, !isActiveConversationStandalone {
            roots.append(contentsOf: project.rootPaths.map { SidebarProject.standardize($0) })
        }
        let activeWS = SidebarProject.standardize(workspacePath)
        if !roots.contains(activeWS) {
            roots.append(activeWS)
        }

        for root in roots where !root.isEmpty {
            let prefix = root.hasSuffix("/") ? root : root + "/"
            if standardizedFile.hasPrefix(prefix) {
                return String(standardizedFile.dropFirst(prefix.count))
            }
        }
        return URL(fileURLWithPath: standardizedFile).lastPathComponent
    }

    public func reloadFileTab(id: UUID) {
        guard let idx = openFileTabs.firstIndex(where: { $0.id == id }) else { return }
        let path = openFileTabs[idx].path
        let url = URL(fileURLWithPath: path)

        if let attrs = try? FileManager.default.attributesOfItem(atPath: path),
           let fileSize = attrs[.size] as? Int,
           fileSize > Self.editorReloadMaxBytes {
            openFileTabs[idx].blockedReason = "文件过大（\(fileSize / 1024) KB），超出内置编辑器 1 MB 限制。"
            return
        }

        guard let data = try? Data(contentsOf: url) else {
            openFileTabs[idx].blockedReason = "无法读取文件内容。"
            return
        }
        if data.prefix(4096).contains(0) {
            openFileTabs[idx].blockedReason = "检测到二进制文件，已阻止编辑。"
            return
        }
        guard let decoded = String(data: data, encoding: .utf8) else {
            openFileTabs[idx].blockedReason = "文件不是 UTF-8 文本编码。"
            return
        }

        openFileTabs[idx].content = decoded
        openFileTabs[idx].savedContent = decoded
        openFileTabs[idx].blockedReason = nil
        statusNotice = "已重新加载 \(openFileTabs[idx].title)"
    }

    public func openBrowserTab() {
        isBrowserTabOpen = true
        rightInspectorMode = .browser
    }

    public func closeBrowserTab() {
        isBrowserTabOpen = false
        if rightInspectorMode == .browser {
            if !openFileTabs.isEmpty {
                if selectedFileTabID == nil || !openFileTabs.contains(where: { $0.id == selectedFileTabID }) {
                    selectedFileTabID = openFileTabs.last?.id
                }
                rightInspectorMode = .files
            } else {
                rightInspectorMode = nil
            }
        }
    }

    public func insertEditorQuoteIntoDraft(
        filePath: String,
        startLine: Int,
        endLine: Int,
        selectedText: String
    ) {
        let cleaned = selectedText.trimmingCharacters(in: .newlines)
        guard !cleaned.isEmpty else { return }
        let targetID = ensureConversationIDForEditorInsertion()
        let relPath = relativeWorkspacePath(for: filePath)
        let lineLabel = startLine == endLine ? "L\(startLine)" : "L\(startLine)-L\(endLine)"
        let lang = codeFenceLanguageTag(for: filePath)
        let block = "`@\(relPath)#\(lineLabel)`\n```\(lang)\n\(cleaned)\n```"

        appendBlockToConversationDraft(block, conversationID: targetID)
        let filename = URL(fileURLWithPath: filePath).lastPathComponent
        statusNotice = "已引用 \(filename):\(lineLabel) 到对话"
    }

    public func addEditorCommentAnnotation(
        tabID: UUID,
        selection: EditorSelectionSnapshot,
        comment: String
    ) {
        let trimmedComment = comment.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedComment.isEmpty,
              let idx = openFileTabs.firstIndex(where: { $0.id == tabID }) else { return }

        let filePath = openFileTabs[idx].path
        let annotation = EditorAnnotation(
            filePath: filePath,
            startLine: selection.startLine,
            endLine: selection.endLine,
            selectedText: selection.selectedText.trimmingCharacters(in: .newlines),
            comment: trimmedComment
        )
        openFileTabs[idx].annotations.append(annotation)
        insertAnnotationBlockIntoDraft(annotation)
        statusNotice = "已将批注插入对话"
    }

    public func reinsertEditorAnnotationIntoDraft(_ annotation: EditorAnnotation) {
        insertAnnotationBlockIntoDraft(annotation)
        let filename = URL(fileURLWithPath: annotation.filePath).lastPathComponent
        statusNotice = "已重新插入 \(filename):\(annotation.lineLabel) 批注到对话"
    }

    public func removeEditorAnnotation(tabID: UUID, annotationID: UUID) {
        guard let idx = openFileTabs.firstIndex(where: { $0.id == tabID }) else { return }
        openFileTabs[idx].annotations.removeAll { $0.id == annotationID }
    }

    // MARK: - Private Formatting & Draft Insertion Helpers

    private func ensureConversationIDForEditorInsertion() -> UUID {
        isShowingAutomations = false
        activeDetailTab = .chat
        if let activeID = activeConversation?.id {
            return activeID
        }
        openDraftConversation(inProjectID: selectedProjectID, switchToChat: true)
        return activeConversation?.id ?? UUID()
    }

    private func insertAnnotationBlockIntoDraft(_ annotation: EditorAnnotation) {
        let targetID = ensureConversationIDForEditorInsertion()
        let relPath = relativeWorkspacePath(for: annotation.filePath)
        let lang = codeFenceLanguageTag(for: annotation.filePath)
        let excerpt = annotation.selectedText.trimmingCharacters(in: .newlines)
        let block: String
        if excerpt.isEmpty {
            block = "> 批注 `@\(relPath)#\(annotation.lineLabel)`：\n评论：\(annotation.comment)"
        } else {
            block = "> 引用 `@\(relPath)#\(annotation.lineLabel)`：\n```\(lang)\n\(excerpt)\n```\n评论：\(annotation.comment)"
        }
        appendBlockToConversationDraft(block, conversationID: targetID)
    }

    private func appendBlockToConversationDraft(_ block: String, conversationID: UUID) {
        let existing = draftByConversation[conversationID] ?? ""
        let trimmedExisting = existing.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmedExisting.isEmpty {
            draftByConversation[conversationID] = block + "\n"
        } else {
            let base = existing.hasSuffix("\n") ? existing : existing + "\n"
            draftByConversation[conversationID] = base + "\n" + block + "\n"
        }
    }

    private func codeFenceLanguageTag(for path: String) -> String {
        switch URL(fileURLWithPath: path).pathExtension.lowercased() {
        case "swift": return "swift"
        case "json", "jsonl": return "json"
        case "ts", "tsx": return "typescript"
        case "js", "jsx", "mjs", "cjs": return "javascript"
        case "py": return "python"
        case "sh", "zsh", "bash": return "bash"
        case "yml", "yaml": return "yaml"
        case "md", "markdown": return "markdown"
        case "html", "htm": return "html"
        case "css", "scss": return "css"
        case "xml", "plist", "svg": return "xml"
        case "sql": return "sql"
        case "rs": return "rust"
        case "go": return "go"
        case "toml": return "toml"
        default: return ""
        }
    }
}
