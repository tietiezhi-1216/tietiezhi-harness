import AppKit
import SwiftUI
import TietiezhiHarnessCore

struct DiscoveredSkillItem: Identifiable, Hashable {
    var id: String { filePath }
    let name: String
    let description: String
    let filePath: String
    let scopeLabel: String
}

enum SkillDirectoryScanner {
    static var globalSkillsRoot: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent(".tietiezhi", isDirectory: true)
            .appendingPathComponent("skills", isDirectory: true)
    }

    static func scan(directory: URL, scopeLabel: String) -> [DiscoveredSkillItem] {
        guard let entries = try? FileManager.default.contentsOfDirectory(
            at: directory,
            includingPropertiesForKeys: [.isDirectoryKey],
            options: [.skipsHiddenFiles]
        ) else {
            return []
        }

        var results: [DiscoveredSkillItem] = []
        for folder in entries {
            let skillFile = folder.appendingPathComponent("SKILL.md")
            guard FileManager.default.fileExists(atPath: skillFile.path) else { continue }
            let (parsedName, parsedDesc) = parseFrontmatter(at: skillFile, fallbackName: folder.lastPathComponent)
            results.append(DiscoveredSkillItem(
                name: parsedName,
                description: parsedDesc,
                filePath: skillFile.path,
                scopeLabel: scopeLabel
            ))
        }
        return results.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    private static func parseFrontmatter(at url: URL, fallbackName: String) -> (String, String) {
        guard let text = try? String(contentsOf: url, encoding: .utf8) else {
            return (fallbackName, "")
        }
        var name = fallbackName
        var desc = ""
        let lines = text.components(separatedBy: .newlines)
        if lines.first?.trimmingCharacters(in: .whitespaces) == "---" {
            for line in lines.dropFirst() {
                let trimmed = line.trimmingCharacters(in: .whitespaces)
                if trimmed == "---" { break }
                if trimmed.hasPrefix("name:") {
                    let val = String(trimmed.dropFirst(5)).trimmingCharacters(in: .whitespaces)
                    if !val.isEmpty { name = val }
                } else if trimmed.hasPrefix("description:") {
                    desc = String(trimmed.dropFirst(12)).trimmingCharacters(in: .whitespaces)
                }
            }
        }
        return (name, desc)
    }
}

// MARK: - Global Skills Settings Pane

@MainActor
private final class GlobalSkillsState: ObservableObject {
    @Published var skills: [DiscoveredSkillItem] = []
    @Published var newSkillName = ""
    @Published var isCreating = false
}

struct GlobalSkillsSettingsPane: View {
    @Bindable var viewModel: AppViewModel
    let onCloseSettings: () -> Void
    @StateObject private var state = GlobalSkillsState()

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                HStack(alignment: .center) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Skills")
                            .font(.system(size: 18, weight: .semibold))
                        Text("全局技能存放于 ~/.tietiezhi/skills/，对所有项目生效；项目专属技能请在左侧「项目」内单独配置。")
                            .font(.system(size: 12))
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button {
                        withAnimation(.easeInOut(duration: 0.14)) {
                            state.isCreating.toggle()
                        }
                    } label: {
                        HStack(spacing: 5) {
                            Image(systemName: "plus").font(.system(size: 11, weight: .semibold))
                            Text("新建 Skill")
                        }
                    }
                    .buttonStyle(HarnessPrimaryButtonStyle())
                }
                .padding(.trailing, 32)

                if state.isCreating {
                    HStack(spacing: 8) {
                        TextField("输入技能目录名（例如：swift-review）", text: $state.newSkillName)
                            .textFieldStyle(.plain)
                            .font(.system(size: 12.5))
                            .padding(.horizontal, 10)
                            .padding(.vertical, 7)
                            .background(HarnessTheme.subtleSurface, in: RoundedRectangle(cornerRadius: 7))
                            .overlay(
                                RoundedRectangle(cornerRadius: 7)
                                    .strokeBorder(HarnessTheme.hairlineBorder, lineWidth: 0.8)
                            )

                        Button("创建并编辑") {
                            createGlobalSkill()
                        }
                        .buttonStyle(HarnessPrimaryButtonStyle(compact: true))
                        .disabled(state.newSkillName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)

                        Button("取消") {
                            state.newSkillName = ""
                            state.isCreating = false
                        }
                        .buttonStyle(HarnessSecondaryButtonStyle(compact: true))
                    }
                }

                Divider().overlay(HarnessTheme.hairlineBorder)

                if state.skills.isEmpty {
                    VStack(spacing: 10) {
                        Image(systemName: "book.closed")
                            .font(.system(size: 24))
                            .foregroundStyle(.tertiary)
                        Text("暂无全局 Skills")
                            .font(.system(size: 13.5, weight: .medium))
                        Text("点击右上角「新建 Skill」创建全局规范，或在下方左侧选择具体项目查看其 .agents/skills/。")
                            .font(.system(size: 12))
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                            .frame(maxWidth: 360)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 48)
                } else {
                    VStack(spacing: 0) {
                        ForEach(Array(state.skills.enumerated()), id: \.element.id) { index, skill in
                            skillRow(skill)
                            if index < state.skills.count - 1 {
                                Divider().overlay(HarnessTheme.hairlineBorder)
                            }
                        }
                    }
                }
            }
            .padding(.horizontal, 28)
            .padding(.vertical, 22)
        }
        .scrollIndicators(.hidden)
        .onAppear { reload() }
    }

    private func skillRow(_ skill: DiscoveredSkillItem) -> some View {
        HStack(spacing: 12) {
            Image(systemName: "book.closed")
                .font(.system(size: 13))
                .foregroundStyle(HarnessTheme.mintAccent)
                .frame(width: 18, height: 18, alignment: .center)

            VStack(alignment: .leading, spacing: 2) {
                Text(skill.name)
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(.primary)
                if !skill.description.isEmpty {
                    Text(skill.description)
                        .font(.system(size: 11.5))
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                }
            }

            Spacer()

            Button("编辑") {
                viewModel.openFile(at: skill.filePath)
                onCloseSettings()
            }
            .buttonStyle(HarnessSecondaryButtonStyle(compact: true))
        }
        .padding(.vertical, 12)
    }

    private func reload() {
        state.skills = SkillDirectoryScanner.scan(
            directory: SkillDirectoryScanner.globalSkillsRoot,
            scopeLabel: "全局"
        )
    }

    private func createGlobalSkill() {
        let slug = state.newSkillName
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: " ", with: "-")
        guard !slug.isEmpty else { return }

        let dir = SkillDirectoryScanner.globalSkillsRoot.appendingPathComponent(slug, isDirectory: true)
        let file = dir.appendingPathComponent("SKILL.md")
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        if !FileManager.default.fileExists(atPath: file.path) {
            let template = """
            ---
            name: \(slug)
            description: 全局技能说明
            ---

            # \(slug)

            在此编写全局规则、工作流与约束。
            """
            try? template.write(to: file, atomically: true, encoding: .utf8)
        }
        state.newSkillName = ""
        state.isCreating = false
        reload()
        viewModel.openFile(at: file.path)
        onCloseSettings()
    }
}

// MARK: - Per-Project Layered Settings Pane (Folders + Project Skills + Project Tool Overrides)

@MainActor
private final class ProjectPaneState: ObservableObject {
    @Published var projectSkills: [DiscoveredSkillItem] = []
}

struct ProjectSettingsPane: View {
    @Bindable var viewModel: AppViewModel
    let projectID: UUID
    let onCloseSettings: () -> Void
    @StateObject private var state = ProjectPaneState()

    private var project: SidebarProject? {
        viewModel.sidebarProjects.first { $0.id == projectID }
    }

    var body: some View {
        if let project {
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    // Header
                    HStack(spacing: 10) {
                        Image(systemName: "folder")
                            .font(.system(size: 16, weight: .medium))
                            .foregroundStyle(.secondary)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(project.name)
                                .font(.system(size: 18, weight: .semibold))
                            Text("项目级配置：工作区目录、项目专属 Skills 以及覆盖全局 Tools 的独立开关。")
                                .font(.system(size: 12))
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                    }
                    .padding(.trailing, 32)

                    Divider().overlay(HarnessTheme.hairlineBorder)

                    // 1. Folders
                    VStack(alignment: .leading, spacing: 10) {
                        HStack {
                            Text("工作区目录")
                                .font(.system(size: 13, weight: .semibold))
                            Spacer()
                            Button {
                                viewModel.addFolderToProject(project.id)
                                reloadSkills(for: project)
                            } label: {
                                HStack(spacing: 4) {
                                    Image(systemName: "plus").font(.system(size: 10.5, weight: .semibold))
                                    Text("添加文件夹")
                                }
                            }
                            .buttonStyle(HarnessSecondaryButtonStyle(compact: true))
                        }

                        VStack(spacing: 0) {
                            ForEach(Array(project.rootPaths.enumerated()), id: \.element) { idx, path in
                                HStack(spacing: 10) {
                                    Image(systemName: "folder")
                                        .font(.system(size: 12))
                                        .foregroundStyle(.secondary)
                                    VStack(alignment: .leading, spacing: 1) {
                                        Text(URL(fileURLWithPath: path).lastPathComponent)
                                            .font(.system(size: 12.5, weight: .medium))
                                        Text(path)
                                            .font(.system(size: 10.5))
                                            .foregroundStyle(.tertiary)
                                            .lineLimit(1)
                                            .truncationMode(.middle)
                                    }
                                    Spacer()
                                    if project.rootPaths.count > 1 {
                                        Button("移除") {
                                            viewModel.removeFolder(path, fromProjectID: project.id)
                                        }
                                        .buttonStyle(HarnessSecondaryButtonStyle(compact: true))
                                    }
                                }
                                .padding(.vertical, 8)
                                if idx < project.rootPaths.count - 1 {
                                    Divider().overlay(HarnessTheme.hairlineBorder)
                                }
                            }
                        }
                    }

                    Divider().overlay(HarnessTheme.hairlineBorder)

                    // 2. Project-level Skills
                    VStack(alignment: .leading, spacing: 10) {
                        Text("项目 Skills（.agents/skills）")
                            .font(.system(size: 13, weight: .semibold))

                        if state.projectSkills.isEmpty {
                            Text("该项目目录下暂未检测到 .agents/skills/*/SKILL.md 文件。")
                                .font(.system(size: 12))
                                .foregroundStyle(.tertiary)
                                .padding(.vertical, 6)
                        } else {
                            VStack(spacing: 0) {
                                ForEach(Array(state.projectSkills.enumerated()), id: \.element.id) { idx, skill in
                                    HStack(spacing: 10) {
                                        Image(systemName: "book.closed")
                                            .font(.system(size: 12))
                                            .foregroundStyle(HarnessTheme.mintAccent)
                                            .frame(width: 16, height: 16, alignment: .center)
                                        VStack(alignment: .leading, spacing: 2) {
                                            Text(skill.name)
                                                .font(.system(size: 12.5, weight: .medium))
                                            if !skill.description.isEmpty {
                                                Text(skill.description)
                                                    .font(.system(size: 11))
                                                    .foregroundStyle(.secondary)
                                                    .lineLimit(1)
                                            }
                                        }
                                        Spacer()
                                        Button("打开") {
                                            viewModel.openFile(at: skill.filePath)
                                            onCloseSettings()
                                        }
                                        .buttonStyle(HarnessSecondaryButtonStyle(compact: true))
                                    }
                                    .padding(.vertical, 8)
                                    if idx < state.projectSkills.count - 1 {
                                        Divider().overlay(HarnessTheme.hairlineBorder)
                                    }
                                }
                            }
                        }
                    }

                    Divider().overlay(HarnessTheme.hairlineBorder)

                    // 3. Project-level Tools Overrides
                    VStack(alignment: .leading, spacing: 10) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("项目 Tools 覆盖")
                                .font(.system(size: 13, weight: .semibold))
                            Text("默认继承全局 Tools 开关，可针对此项目单独关闭特定工具。")
                                .font(.system(size: 11.5))
                                .foregroundStyle(.secondary)
                        }

                        VStack(spacing: 0) {
                            ForEach(Array(viewModel.toolSettings.enumerated()), id: \.element.id) { idx, tool in
                                let globallyEnabled = tool.isEnabled
                                let projectAllowed = globallyEnabled && !project.disabledToolIDs.contains(tool.toolID)
                                HStack(spacing: 10) {
                                    VStack(alignment: .leading, spacing: 1) {
                                        HStack(spacing: 8) {
                                            Text(tool.displayName)
                                                .font(.system(size: 12.5, weight: .medium))
                                                .foregroundStyle(globallyEnabled ? .primary : .tertiary)
                                            Text(tool.toolID)
                                                .font(.system(size: 10.5, design: .monospaced))
                                                .foregroundStyle(.tertiary)
                                        }
                                        if !globallyEnabled {
                                            Text("已在全局 Tools 中关闭")
                                                .font(.system(size: 10.5))
                                                .foregroundStyle(.tertiary)
                                        }
                                    }
                                    Spacer()
                                    Toggle("", isOn: Binding(
                                        get: { projectAllowed },
                                        set: { val in
                                            viewModel.setProjectToolEnabled(val, toolID: tool.toolID, projectID: project.id)
                                        }
                                    ))
                                    .toggleStyle(.switch)
                                    .tint(HarnessTheme.mintAccent)
                                    .controlSize(.small)
                                    .labelsHidden()
                                    .disabled(!globallyEnabled)
                                }
                                .padding(.vertical, 7)

                                if idx < viewModel.toolSettings.count - 1 {
                                    Divider().overlay(HarnessTheme.hairlineBorder)
                                }
                            }
                        }
                    }
                }
                .padding(.horizontal, 28)
                .padding(.vertical, 22)
            }
            .scrollIndicators(.hidden)
            .onAppear { reloadSkills(for: project) }
            .onChange(of: projectID) { _, _ in
                if let current = self.project { reloadSkills(for: current) }
            }
        } else {
            Text("项目不存在")
                .font(.system(size: 13))
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private func reloadSkills(for project: SidebarProject) {
        var collected: [DiscoveredSkillItem] = []
        for root in project.rootPaths {
            let skillsDir = URL(fileURLWithPath: root, isDirectory: true)
                .appendingPathComponent(".agents/skills", isDirectory: true)
            collected.append(contentsOf: SkillDirectoryScanner.scan(
                directory: skillsDir,
                scopeLabel: URL(fileURLWithPath: root).lastPathComponent
            ))
        }
        state.projectSkills = collected
    }
}
