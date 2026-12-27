import Foundation
import Testing
@testable import TietiezhiHarnessCore

@Suite("Tools & macOS Integration Tests")
struct ToolsAndMacOSIntegrationTests {
    @Test("Zero-approval workspace file tools: write, read, edit, list, search")
    func testWorkspaceFileTools() async throws {
        let fixture = try TempDirectoryFixture(prefix: "tietiezhi-tools")
        defer { fixture.cleanup() }

        let registry = ToolRegistry.defaultRegistry(
            calendarService: MockCalendarService(),
            reminderService: MockReminderService(),
            notificationService: MockNotificationService()
        )
        let agent = AgentProfile.builtInPresets[0]
        var settings = ToolSettingItem.builtInDefaults
        if let idx = settings.firstIndex(where: { $0.toolID == "read_file" }) {
            settings[idx].parameters["maxReadBytes"] = "1024"
        }
        if let idx = settings.firstIndex(where: { $0.toolID == "search_text" }) {
            settings[idx].parameters["maxResults"] = "2"
        }
        let context = ToolExecutionContext(workspacePath: fixture.path, settingsList: settings)

        // 1. write_file creates nested directories
        let writeRes = await registry.execute(
            toolName: "write_file",
            argumentsJSON: #"{"path":"src/App.swift","content":"line1\nfoo bar\nfoo baz\nline4"}"#,
            agent: agent,
            settings: settings,
            context: context
        )
        #expect(!writeRes.isError)
        #expect(FileManager.default.fileExists(atPath: fixture.fileURL("src/App.swift").path))

        // 2. read_file with start_line / end_line
        let readSlice = await registry.execute(
            toolName: "read_file",
            argumentsJSON: #"{"path":"src/App.swift","start_line":2,"end_line":3}"#,
            agent: agent,
            settings: settings,
            context: context
        )
        #expect(!readSlice.isError)
        #expect(readSlice.output == "2: foo bar\n3: foo baz")

        // 3. read_file enforces maxReadBytes truncation
        let bigContent = String(repeating: "A", count: 2500)
        _ = await registry.execute(
            toolName: "write_file",
            argumentsJSON: #"{"path":"big.txt","content":"\#(bigContent)"}"#,
            agent: agent,
            settings: settings,
            context: context
        )
        let bigRead = await registry.execute(
            toolName: "read_file",
            argumentsJSON: #"{"path":"big.txt"}"#,
            agent: agent,
            settings: settings,
            context: context
        )
        #expect(!bigRead.isError)
        #expect(bigRead.output.contains("[Truncated at maxReadBytes=1024]"))

        // 4. edit_file rejects ambiguous match unless replace_all=true
        let ambiguousEdit = await registry.execute(
            toolName: "edit_file",
            argumentsJSON: #"{"path":"src/App.swift","old_text":"foo","new_text":"qux"}"#,
            agent: agent,
            settings: settings,
            context: context
        )
        #expect(ambiguousEdit.isError)
        #expect(ambiguousEdit.output.contains("2 occurrences"))

        let replaceAllEdit = await registry.execute(
            toolName: "edit_file",
            argumentsJSON: #"{"path":"src/App.swift","old_text":"foo","new_text":"qux","replace_all":true}"#,
            agent: agent,
            settings: settings,
            context: context
        )
        #expect(!replaceAllEdit.isError)
        let editedText = try String(contentsOf: fixture.fileURL("src/App.swift"), encoding: .utf8)
        #expect(editedText == "line1\nqux bar\nqux baz\nline4")

        // 5. list_directory skips .git and respects max_depth
        try fixture.writeFile(".git/HEAD", content: "ref: refs/heads/main")
        try fixture.writeFile("a/b/c.txt", content: "deep")

        let listShallow = await registry.execute(
            toolName: "list_directory",
            argumentsJSON: #"{"max_depth":1}"#,
            agent: agent,
            settings: settings,
            context: context
        )
        #expect(!listShallow.isError)
        #expect(!listShallow.output.contains(".git"))
        #expect(listShallow.output.contains("src/"))
        #expect(!listShallow.output.contains("App.swift"))

        let listHidden = await registry.execute(
            toolName: "list_directory",
            argumentsJSON: #"{"max_depth":3,"include_hidden":true}"#,
            agent: agent,
            settings: settings,
            context: context
        )
        #expect(listHidden.output.contains(".git/"))
        #expect(listHidden.output.contains("c.txt"))

        // 6. search_text supports literal, regex, and maxResults cap
        try fixture.writeFile("src/Other.swift", content: "qux one\nqux two\nqux three")
        let searchCapped = await registry.execute(
            toolName: "search_text",
            argumentsJSON: #"{"query":"qux"}"#,
            agent: agent,
            settings: settings,
            context: context
        )
        #expect(!searchCapped.isError)
        #expect(searchCapped.output.split(separator: "\n").count == 2)

        let searchRegex = await registry.execute(
            toolName: "search_text",
            argumentsJSON: #"{"query":"qux\\s+(bar|baz)","is_regex":true,"max_results":10}"#,
            agent: agent,
            settings: settings,
            context: context
        )
        #expect(!searchRegex.isError)
        #expect(searchRegex.output.contains("App.swift:2: qux bar"))
        #expect(searchRegex.output.contains("App.swift:3: qux baz"))

        let badRegex = await registry.execute(
            toolName: "search_text",
            argumentsJSON: #"{"query":"[unclosed","is_regex":true}"#,
            agent: agent,
            settings: settings,
            context: context
        )
        #expect(badRegex.isError)
    }

    @Test("run_shell executes non-interactively, caps output, and kills process group on timeout")
    func testRunShellExecutionOutputCapAndTimeout() async throws {
        let fixture = try TempDirectoryFixture(prefix: "tietiezhi-shell")
        defer { fixture.cleanup() }

        let registry = ToolRegistry.defaultRegistry(
            calendarService: MockCalendarService(),
            reminderService: MockReminderService(),
            notificationService: MockNotificationService()
        )
        let agent = AgentProfile.builtInPresets[0]
        var settings = ToolSettingItem.builtInDefaults
        if let idx = settings.firstIndex(where: { $0.toolID == "run_shell" }) {
            settings[idx].parameters["shellTimeoutSeconds"] = "1"
            settings[idx].parameters["maxReadBytes"] = "1024"
        }
        let context = ToolExecutionContext(workspacePath: fixture.path, settingsList: settings)

        // Normal command & exit code
        let okRes = await registry.execute(
            toolName: "run_shell",
            argumentsJSON: #"{"command":"pwd && echo __SHELL_OK__"}"#,
            agent: agent,
            settings: settings,
            context: context
        )
        #expect(!okRes.isError)
        #expect(okRes.output.contains("__SHELL_OK__"))

        // Non-zero exit
        let failRes = await registry.execute(
            toolName: "run_shell",
            argumentsJSON: #"{"command":"echo oops >&2; exit 7"}"#,
            agent: agent,
            settings: settings,
            context: context
        )
        #expect(failRes.isError)
        #expect(failRes.output.contains("exit_code=7"))
        #expect(failRes.output.contains("oops"))

        // Output cap truncation
        let capRes = await registry.execute(
            toolName: "run_shell",
            argumentsJSON: #"{"command":"python3 -c 'print(\"X\" * 4000)'"}"#,
            agent: agent,
            settings: settings,
            context: context
        )
        #expect(!capRes.isError)
        #expect(capRes.output.contains("[Output truncated at maxReadBytes=1024]"))

        // Timeout kills process group (subshell + sleep)
        let markerFile = fixture.fileURL("should_not_exist.txt")
        let timeoutRes = await registry.execute(
            toolName: "run_shell",
            argumentsJSON: #"{"command":"(sleep 8 && touch \#(markerFile.path)) & wait"}"#,
            agent: agent,
            settings: settings,
            context: context
        )
        #expect(timeoutRes.isError)
        #expect(timeoutRes.output.contains("Timed out after 1s"))
        #expect(!FileManager.default.fileExists(atPath: markerFile.path))
    }

    @Test("ToolRegistry enforces per-agent and per-ToolSettingItem enable/disable controls")
    func testToolRegistryFilteringAndDisablement() async throws {
        let fixture = try TempDirectoryFixture(prefix: "tietiezhi-registry")
        defer { fixture.cleanup() }

        let registry = ToolRegistry.defaultRegistry(
            calendarService: MockCalendarService(),
            reminderService: MockReminderService(),
            notificationService: MockNotificationService()
        )
        let planner = try #require(AgentProfile.builtInPresets.first { $0.id == AgentProfile.plannerID })
        var settings = ToolSettingItem.builtInDefaults

        // Plan agent does NOT have write_file or run_shell enabled
        let plannerSchemas = registry.enabledToolSchemas(for: planner, settings: settings).map(\.name)
        #expect(plannerSchemas.contains("read_file"))
        #expect(!plannerSchemas.contains("write_file"))
        #expect(!plannerSchemas.contains("run_shell"))

        let deniedByAgent = await registry.execute(
            toolName: "write_file",
            argumentsJSON: #"{"path":"blocked.txt","content":"nope"}"#,
            agent: planner,
            settings: settings,
            context: ToolExecutionContext(workspacePath: fixture.path, settingsList: settings)
        )
        #expect(deniedByAgent.isError)
        #expect(deniedByAgent.output.contains("disabled"))

        // Disabling read_file in ToolSettingItem disables it even for DefaultDeveloper
        if let idx = settings.firstIndex(where: { $0.toolID == "read_file" }) {
            settings[idx].isEnabled = false
        }
        let dev = AgentProfile.builtInPresets[0]
        #expect(!registry.enabledToolSchemas(for: dev, settings: settings).map(\.name).contains("read_file"))
        let deniedBySetting = await registry.execute(
            toolName: "read_file",
            argumentsJSON: #"{"path":"any.txt"}"#,
            agent: dev,
            settings: settings,
            context: ToolExecutionContext(workspacePath: fixture.path, settingsList: settings)
        )
        #expect(deniedBySetting.isError)
    }

    @Test("macOS native tools operate against MockCalendar/Reminder/Notification services with custom defaults")
    func testMacOSNativeToolsWithMocks() async throws {
        let now = Date()
        let calService = MockCalendarService(initialEvents: [
            CalendarEventDTO(
                title: "Existing Sync",
                startDate: now.addingTimeInterval(600),
                endDate: now.addingTimeInterval(3600),
                calendarName: "Work"
            ),
        ])
        let remService = MockReminderService(initialReminders: [
            ReminderItemDTO(title: "Done task", isCompleted: true, listName: "Engineering"),
            ReminderItemDTO(title: "Open task", isCompleted: false, listName: "Engineering"),
        ])
        let notifService = MockNotificationService()

        let registry = ToolRegistry.defaultRegistry(
            calendarService: calService,
            reminderService: remService,
            notificationService: notifService
        )
        let planner = try #require(AgentProfile.builtInPresets.first { $0.id == AgentProfile.plannerID })
        var settings = ToolSettingItem.builtInDefaults
        for idx in settings.indices {
            if settings[idx].toolID == "calendar_create_event" || settings[idx].toolID == "calendar_list_events" {
                settings[idx].parameters["defaultCalendarName"] = "Work"
            }
            if settings[idx].toolID == "reminders_create" || settings[idx].toolID == "reminders_list" {
                settings[idx].parameters["defaultReminderList"] = "Engineering"
            }
        }
        let context = ToolExecutionContext(workspacePath: "/tmp", settingsList: settings)

        let iso = ISO8601DateFormatter()
        let startISO = iso.string(from: now)
        let endISO = iso.string(from: now.addingTimeInterval(7200))

        let listCalRes = await registry.execute(
            toolName: "calendar_list_events",
            argumentsJSON: #"{"start_iso":"\#(startISO)","end_iso":"\#(endISO)"}"#,
            agent: planner,
            settings: settings,
            context: context
        )
        #expect(!listCalRes.isError)
        #expect(listCalRes.output.contains("[Work] Existing Sync"))

        let createCalRes = await registry.execute(
            toolName: "calendar_create_event",
            argumentsJSON: #"{"title":"Design Review","start_iso":"\#(startISO)","end_iso":"\#(endISO)","location":"Room 1"}"#,
            agent: planner,
            settings: settings,
            context: context
        )
        #expect(!createCalRes.isError)
        #expect(createCalRes.output.contains("Design Review"))
        #expect(await calService.events.count == 2)
        #expect(await calService.events.last?.calendarName == "Work")

        let listRemOpen = await registry.execute(
            toolName: "reminders_list",
            argumentsJSON: #"{"include_completed":false}"#,
            agent: planner,
            settings: settings,
            context: context
        )
        #expect(!listRemOpen.isError)
        #expect(listRemOpen.output.contains("Open task"))
        #expect(!listRemOpen.output.contains("Done task"))

        let createRemRes = await registry.execute(
            toolName: "reminders_create",
            argumentsJSON: #"{"title":"Ship MVP","priority":1}"#,
            agent: planner,
            settings: settings,
            context: context
        )
        #expect(!createRemRes.isError)
        #expect(createRemRes.output.contains("[Engineering]"))
        #expect(await remService.reminders.count == 3)

        let notifRes = await registry.execute(
            toolName: "schedule_notification",
            argumentsJSON: #"{"title":"Build Ready","body":"All tests green","delay_seconds":10}"#,
            agent: planner,
            settings: settings,
            context: context
        )
        #expect(!notifRes.isError)
        #expect(await notifService.scheduled.count == 1)
    }

    @Test("Live UserNotificationService degrades gracefully without crashing in unbundled test runner")
    func testUnbundledUserNotificationServiceFallback() async throws {
        #expect(UserNotificationService.isRunningInAppBundle == false)
        let service = UserNotificationService()
        let desc = await service.availabilityDescription()
        #expect(!desc.isEmpty)

        let result = try await service.scheduleNotification(
            title: "Test",
            body: "Unbundled test",
            triggerDate: Date().addingTimeInterval(5)
        )
        #expect(result.deliveredViaSystemCenter == false)
        #expect(result.title == "Test")
        #expect(result.statusMessage.contains("Unbundled"))
    }

    @Test("Osaurus agent presets enforce distinct tool subsets and all 17 built-in tools register cleanly")
    func testOsaurusAgentsAndToolRegistration() async throws {
        let registry = ToolRegistry.defaultRegistry()
        #expect(registry.allTools().count == ToolSettingItem.builtInDefaults.count)
        #expect(registry.tool(id: "web_fetch") != nil)
        #expect(registry.tool(id: "web_search") != nil)
        #expect(registry.tool(id: "notes_list") != nil)
        #expect(registry.tool(id: "notes_create") != nil)
        #expect(registry.tool(id: "mail_list_unread") != nil)
        #expect(registry.tool(id: "mail_draft") != nil)

        let presets = AgentProfile.builtInPresets
        #expect(presets.count == 5)
        let scout = try #require(presets.first { $0.id == AgentProfile.scoutID })
        let courier = try #require(presets.first { $0.id == AgentProfile.courierID })
        #expect(scout.enabledToolIDs.contains("web_search"))
        #expect(!scout.enabledToolIDs.contains("run_shell"))
        #expect(courier.enabledToolIDs.contains("mail_draft"))
        #expect(!courier.enabledToolIDs.contains("write_file"))
    }
}
