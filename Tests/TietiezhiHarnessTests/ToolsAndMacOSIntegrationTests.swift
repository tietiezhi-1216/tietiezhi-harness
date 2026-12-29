import Foundation
import Testing
@testable import TietiezhiHarnessCore

@Suite("Tools & macOS Integration Tests")
struct ToolsAndMacOSIntegrationTests {
    @Test("Zero-approval workspace file tools: write, read/list, edit/batch-edit, search")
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
        if let idx = settings.firstIndex(where: { $0.toolID == "file_read" }) {
            settings[idx].parameters["maxReadBytes"] = "1024"
        }
        if let idx = settings.firstIndex(where: { $0.toolID == "file_search" }) {
            settings[idx].parameters["maxResults"] = "2"
        }
        let context = ToolExecutionContext(workspacePath: fixture.path, settingsList: settings)

        // 1. file_write creates nested directories
        let writeRes = await registry.execute(
            toolName: "file_write",
            argumentsJSON: #"{"path":"src/App.swift","content":"line1\nfoo bar\nfoo baz\nline4"}"#,
            agent: agent,
            settings: settings,
            context: context
        )
        #expect(!writeRes.isError)
        #expect(FileManager.default.fileExists(atPath: fixture.fileURL("src/App.swift").path))

        // 2. file_read with start_line / end_line
        let readSlice = await registry.execute(
            toolName: "file_read",
            argumentsJSON: #"{"path":"src/App.swift","start_line":2,"end_line":3}"#,
            agent: agent,
            settings: settings,
            context: context
        )
        #expect(!readSlice.isError)
        #expect(readSlice.output == "2: foo bar\n3: foo baz")

        // 3. file_read enforces maxReadBytes truncation
        let bigContent = String(repeating: "A", count: 2500)
        _ = await registry.execute(
            toolName: "file_write",
            argumentsJSON: #"{"path":"big.txt","content":"\#(bigContent)"}"#,
            agent: agent,
            settings: settings,
            context: context
        )
        let bigRead = await registry.execute(
            toolName: "file_read",
            argumentsJSON: #"{"path":"big.txt"}"#,
            agent: agent,
            settings: settings,
            context: context
        )
        #expect(!bigRead.isError)
        #expect(bigRead.output.contains("[Truncated at maxReadBytes=1024]"))

        // 4. file_edit rejects ambiguous match unless replace_all=true
        let ambiguousEdit = await registry.execute(
            toolName: "file_edit",
            argumentsJSON: #"{"path":"src/App.swift","old_text":"foo","new_text":"qux"}"#,
            agent: agent,
            settings: settings,
            context: context
        )
        #expect(ambiguousEdit.isError)
        #expect(ambiguousEdit.output.contains("2 occurrences"))

        let replaceAllEdit = await registry.execute(
            toolName: "file_edit",
            argumentsJSON: #"{"path":"src/App.swift","old_text":"foo","new_text":"qux","replace_all":true}"#,
            agent: agent,
            settings: settings,
            context: context
        )
        #expect(!replaceAllEdit.isError)
        let editedText = try String(contentsOf: fixture.fileURL("src/App.swift"), encoding: .utf8)
        #expect(editedText == "line1\nqux bar\nqux baz\nline4")

        // 4b. file_edit batch edits apply atomically and roll back if any edit fails
        let batchFail = await registry.execute(
            toolName: "file_edit",
            argumentsJSON: #"{"path":"src/App.swift","edits":[{"old_text":"line1","new_text":"HEAD"},{"old_text":"NOT_FOUND","new_text":"X"}]}"#,
            agent: agent,
            settings: settings,
            context: context
        )
        #expect(batchFail.isError)
        #expect(batchFail.output.contains("edit #2"))
        let unchangedAfterRollback = try String(contentsOf: fixture.fileURL("src/App.swift"), encoding: .utf8)
        #expect(unchangedAfterRollback == "line1\nqux bar\nqux baz\nline4")

        let batchOk = await registry.execute(
            toolName: "file_edit",
            argumentsJSON: #"{"path":"src/App.swift","edits":[{"old_text":"line1","new_text":"header"},{"old_text":"line4","new_text":"footer"}]}"#,
            agent: agent,
            settings: settings,
            context: context
        )
        #expect(!batchOk.isError)
        #expect(batchOk.output.contains("2 replacement(s)"))
        let batchEditedText = try String(contentsOf: fixture.fileURL("src/App.swift"), encoding: .utf8)
        #expect(batchEditedText == "header\nqux bar\nqux baz\nfooter")

        // 5. file_read on directory (or omitted path) skips .git and respects max_depth
        try fixture.writeFile(".git/HEAD", content: "ref: refs/heads/main")
        try fixture.writeFile("a/b/c.txt", content: "deep")

        let listShallow = await registry.execute(
            toolName: "file_read",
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
            toolName: "file_read",
            argumentsJSON: #"{"path":".","max_depth":3,"include_hidden":true}"#,
            agent: agent,
            settings: settings,
            context: context
        )
        #expect(!listHidden.isError)
        #expect(listHidden.output.contains(".git/"))
        #expect(listHidden.output.contains("c.txt"))

        // 6. file_search supports literal, regex, and maxResults cap
        try fixture.writeFile("src/Other.swift", content: "qux one\nqux two\nqux three")
        let searchCapped = await registry.execute(
            toolName: "file_search",
            argumentsJSON: #"{"query":"qux"}"#,
            agent: agent,
            settings: settings,
            context: context
        )
        #expect(!searchCapped.isError)
        #expect(searchCapped.output.split(separator: "\n").count == 2)

        let searchRegex = await registry.execute(
            toolName: "file_search",
            argumentsJSON: #"{"query":"qux\\s+(bar|baz)","is_regex":true,"max_results":10}"#,
            agent: agent,
            settings: settings,
            context: context
        )
        #expect(!searchRegex.isError)
        #expect(searchRegex.output.contains("App.swift:2: qux bar"))
        #expect(searchRegex.output.contains("App.swift:3: qux baz"))

        let badRegex = await registry.execute(
            toolName: "file_search",
            argumentsJSON: #"{"query":"[unclosed","is_regex":true}"#,
            agent: agent,
            settings: settings,
            context: context
        )
        #expect(badRegex.isError)
    }

    @Test("shell_run executes non-interactively, caps output, and kills process group on timeout")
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
        if let idx = settings.firstIndex(where: { $0.toolID == "shell_run" }) {
            settings[idx].parameters["shellTimeoutSeconds"] = "1"
            settings[idx].parameters["maxReadBytes"] = "1024"
        }
        let context = ToolExecutionContext(workspacePath: fixture.path, settingsList: settings)

        // Normal command & exit code
        let okRes = await registry.execute(
            toolName: "shell_run",
            argumentsJSON: #"{"command":"pwd && echo __SHELL_OK__"}"#,
            agent: agent,
            settings: settings,
            context: context
        )
        #expect(!okRes.isError)
        #expect(okRes.output.contains("__SHELL_OK__"))

        // Non-zero exit
        let failRes = await registry.execute(
            toolName: "shell_run",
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
            toolName: "shell_run",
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
            toolName: "shell_run",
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

        // Planner agent does NOT have file_write or shell_run enabled
        let plannerSchemas = registry.enabledToolSchemas(for: planner, settings: settings).map(\.name)
        #expect(plannerSchemas.contains("file_read"))
        #expect(!plannerSchemas.contains("file_write"))
        #expect(!plannerSchemas.contains("shell_run"))

        let deniedByAgent = await registry.execute(
            toolName: "file_write",
            argumentsJSON: #"{"path":"blocked.txt","content":"nope"}"#,
            agent: planner,
            settings: settings,
            context: ToolExecutionContext(workspacePath: fixture.path, settingsList: settings)
        )
        #expect(deniedByAgent.isError)
        #expect(deniedByAgent.output.contains("disabled"))

        // Disabling file_read in ToolSettingItem disables it even for Builder
        if let idx = settings.firstIndex(where: { $0.toolID == "file_read" }) {
            settings[idx].isEnabled = false
        }
        let dev = AgentProfile.builtInPresets[0]
        #expect(!registry.enabledToolSchemas(for: dev, settings: settings).map(\.name).contains("file_read"))
        let deniedBySetting = await registry.execute(
            toolName: "file_read",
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
            if settings[idx].toolID == "calendar_create" || settings[idx].toolID == "calendar_list" {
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
            toolName: "calendar_list",
            argumentsJSON: #"{"start_iso":"\#(startISO)","end_iso":"\#(endISO)"}"#,
            agent: planner,
            settings: settings,
            context: context
        )
        #expect(!listCalRes.isError)
        #expect(listCalRes.output.contains("[Work] Existing Sync"))

        let createCalRes = await registry.execute(
            toolName: "calendar_create",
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
            toolName: "notification_schedule",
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

    @Test("Osaurus agent presets enforce distinct tool subsets and all 17 domain_action tools register cleanly")
    func testOsaurusAgentsAndToolRegistration() async throws {
        let registry = ToolRegistry.defaultRegistry()
        #expect(registry.allTools().count == ToolSettingItem.builtInDefaults.count)
        #expect(registry.allTools().count == 17)
        #expect(registry.tool(id: "file_read") != nil)
        #expect(registry.tool(id: "file_write") != nil)
        #expect(registry.tool(id: "file_edit") != nil)
        #expect(registry.tool(id: "file_search") != nil)
        #expect(registry.tool(id: "shell_run") != nil)
        #expect(registry.tool(id: "list_directory") == nil)
        #expect(registry.tool(id: "web_fetch") != nil)
        #expect(registry.tool(id: "web_search") != nil)
        #expect(registry.tool(id: "notes_list") != nil)
        #expect(registry.tool(id: "notes_search") != nil)
        #expect(registry.tool(id: "notes_create") != nil)
        #expect(registry.tool(id: "mail_list_unread") != nil)
        #expect(registry.tool(id: "mail_draft") != nil)

        // Validate notes_search parameter guard without invoking live Notes.app / TCC
        let keeper = try #require(AgentProfile.builtInPresets.first { $0.id == AgentProfile.keeperID })
        let missingQueryRes = await registry.execute(
            toolName: "notes_search",
            argumentsJSON: #"{}"#,
            agent: keeper,
            settings: ToolSettingItem.builtInDefaults,
            context: ToolExecutionContext(workspacePath: "/tmp", settingsList: ToolSettingItem.builtInDefaults)
        )
        #expect(missingQueryRes.isError)
        #expect(missingQueryRes.output.contains("query"))

        let presets = AgentProfile.builtInPresets
        #expect(presets.count == 6)
        #expect(presets.map(\.name) == ["Tietiezhi", "Builder", "Planner", "Scout", "Keeper", "Courier"])
        let tietiezhi = try #require(presets.first { $0.id == AgentProfile.tietiezhiID })
        #expect(tietiezhi.enabledToolIDs.count == ToolSettingItem.builtInDefaults.count)
        #expect(tietiezhi.resolvedAvatarPreset == .tietiezhi)
        let scout = try #require(presets.first { $0.id == AgentProfile.scoutID })
        let courier = try #require(presets.first { $0.id == AgentProfile.courierID })
        #expect(scout.enabledToolIDs.contains("web_search"))
        #expect(!scout.enabledToolIDs.contains("shell_run"))
        #expect(keeper.enabledToolIDs.contains("notes_search"))
        #expect(courier.enabledToolIDs.contains("mail_draft"))
        #expect(!courier.enabledToolIDs.contains("file_write"))
    }

    @Test("AgentAvatarPreset covers all 10 octopus presets and SQLite v2 -> v3 migration persists avatar_id and seeds Tietiezhi #1")
    func testAgentAvatarPresetsAndSQLiteV3Migration() async throws {
        #expect(AgentAvatarPreset.allCases.count == 10)
        #expect(AgentProfile.builtInPresets.map(\.resolvedAvatarPreset) == [
            .tietiezhi, .builder, .planner, .scout, .keeper, .courier,
        ])

        // Simulate a real v2 file-backed SQLite database (no avatar_id column on agents, no Tietiezhi row yet)
        let fixture = try TempDirectoryFixture(prefix: "tietiezhi-v2-v3-avatar")
        defer { fixture.cleanup() }
        let dbURL = fixture.fileURL("v2.sqlite")
        do {
            let db = try SQLiteDatabase(url: dbURL)
            // Rebuild agents table as legacy v2 schema without avatar_id and downgrade user_version to 2
            try await db.inTransaction { conn in
                try SQLiteDatabase.executeRaw("DROP TABLE agents;", on: conn)
                try SQLiteDatabase.executeRaw(
                    """
                    CREATE TABLE agents (
                        id TEXT PRIMARY KEY,
                        name TEXT NOT NULL,
                        summary TEXT NOT NULL,
                        system_prompt TEXT NOT NULL,
                        default_vendor TEXT NOT NULL,
                        default_model_id TEXT NOT NULL,
                        default_thinking_level TEXT NOT NULL,
                        enabled_tool_ids_json TEXT NOT NULL,
                        max_tool_iterations INTEGER NOT NULL,
                        compaction_threshold_ratio REAL NOT NULL,
                        is_built_in INTEGER NOT NULL DEFAULT 0,
                        created_at REAL NOT NULL,
                        updated_at REAL NOT NULL
                    );
                    """,
                    on: conn
                )
                try SQLiteDatabase.execute(
                    """
                    INSERT INTO agents (
                        id, name, summary, system_prompt, default_vendor, default_model_id,
                        default_thinking_level, enabled_tool_ids_json, max_tool_iterations,
                        compaction_threshold_ratio, is_built_in, created_at, updated_at
                    ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?);
                    """,
                    params: [
                        .text(AgentProfile.defaultDeveloperID.uuidString), .text("Builder"), .text("s"), .text("p"),
                        .text("openai"), .text("gpt-5.4"), .text("medium"),
                        .text(#"["file_read","file_write","file_edit","file_search","shell_run","web_fetch"]"#),
                        .int(12), .double(0.75), .bool(true), .double(1_766_000_000), .double(1_766_000_000),
                    ],
                    on: conn
                )
                try SQLiteDatabase.executeRaw("PRAGMA user_version = 2;", on: conn)
            }
        }

        // Reopen with HarnessStore.open -> runs v2->v3 migration + seedDefaults
        let store = try await HarnessStore.open(url: dbURL)
        let agents = try await store.listAgents()
        #expect(agents.count == 6)
        #expect(agents.first?.id == AgentProfile.tietiezhiID)
        #expect(agents.first?.name == "Tietiezhi")
        #expect(agents.first?.avatarID == "tietiezhi")

        let builder = try #require(agents.first { $0.id == AgentProfile.defaultDeveloperID })
        #expect(builder.avatarID == "builder")

        // Verify all 11 modular octopus dimensions and preset round-trips
        #expect(OctopusBodyColor.allCases.count == 12)
        #expect(OctopusPattern.allCases.count == 7)
        #expect(OctopusExpression.allCases.count == 10)
        #expect(OctopusCheekStyle.allCases.count == 7)
        #expect(OctopusHeadwear.allCases.count == 16)
        #expect(OctopusEyewear.allCases.count == 8)
        #expect(OctopusNeckwear.allCases.count == 8)
        #expect(OctopusLeftProp.allCases.count == 14)
        #expect(OctopusRightProp.allCases.count == 14)
        #expect(OctopusAura.allCases.count == 7)
        #expect(OctopusBackdrop.allCases.count == 8)

        #expect(Set(AgentAvatarPreset.allCases.map(\.recipe)).count == 10)
        for preset in AgentAvatarPreset.allCases {
            #expect(OctopusAvatarRecipe(encodedID: preset.rawValue) == preset.recipe)
            #expect(OctopusAvatarRecipe(encodedID: preset.recipe.encodedID) == preset.recipe)
        }

        // Backwards compatibility with legacy 7-field octo:v1: recipes
        let legacyV1 = try #require(
            OctopusAvatarRecipe(encodedID: "octo:v1:sakura:wink:crown:sunglasses:scarf:coffee:code_card")
        )
        #expect(legacyV1.bodyTone == .preset(.sakura))
        #expect(legacyV1.pattern == .solid)
        #expect(legacyV1.expression == .wink)
        #expect(legacyV1.cheekStyle == .classic)
        #expect(legacyV1.headwear == .crown)
        #expect(legacyV1.eyewear == .sunglasses)
        #expect(legacyV1.neckwear == .scarf)
        #expect(legacyV1.leftProp == .coffee)
        #expect(legacyV1.rightProp == .codeCard)
        #expect(legacyV1.aura == .none)
        #expect(legacyV1.backdrop == .none)

        // Malformed v1 / v2 / hex tokens return nil
        #expect(OctopusAvatarRecipe(encodedID: "octo:v1:bad:recipe") == nil)
        #expect(OctopusAvatarRecipe(encodedID: "octo:v2:#ZZZZZZ:solid:happy:classic:none:none:none:none:none:none:none") == nil)
        #expect(OctopusPaletteRGB.normalizeHex("7c5cff") == "#7C5CFF")
        #expect(OctopusPaletteRGB.normalizeHex("#12345") == nil)

        // Custom #RRGGBB color-wheel 11-dimension octo:v2: recipe round-trips and persists across reopens
        let customRecipe = OctopusAvatarRecipe(
            bodyTone: .custom(hex: "#7C5CFF"),
            pattern: .starSpots,
            expression: .smug,
            cheekStyle: .bandaid,
            headwear: .beret,
            eyewear: .catEye,
            neckwear: .cape,
            leftProp: .gamepad,
            rightProp: .boba,
            aura: .zzz,
            backdrop: .starfield
        )
        #expect(customRecipe.encodedID.hasPrefix("octo:v2:#7C5CFF:"))
        #expect(OctopusAvatarRecipe(encodedID: customRecipe.encodedID) == customRecipe)
        #expect(customRecipe.bodyTone.palette == OctopusColorPalette.harmonized(fromHex: "#7C5CFF"))

        var customBuilder = builder
        customBuilder.avatarID = customRecipe.encodedID
        try await store.saveAgent(customBuilder)
        try await store.seedDefaults()

        let reopenedStore = try await HarnessStore.open(url: dbURL)
        let reloadedBuilder = try #require(try await reopenedStore.loadAgent(id: AgentProfile.defaultDeveloperID))
        #expect(reloadedBuilder.avatarID == customRecipe.encodedID)
        #expect(reloadedBuilder.resolvedAvatarRecipe == customRecipe)
    }

    @Test("HarnessStore seedDefaults migrates legacy Build/Plan names and legacy tool IDs losslessly and idempotently")
    func testLegacyAgentAndToolIDMigration() async throws {
        let db = try SQLiteDatabase(url: nil)
        let store = HarnessStore(database: db)

        // Populate legacy Build/Plan/Keeper rows and legacy tool_settings rows directly
        try await db.inTransaction { conn in
            try SQLiteDatabase.execute(
                """
                INSERT INTO agents (
                    id, name, summary, system_prompt, default_vendor, default_model_id,
                    default_thinking_level, enabled_tool_ids_json, max_tool_iterations,
                    compaction_threshold_ratio, is_built_in, created_at, updated_at
                ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?);
                """,
                params: [
                    .text(AgentProfile.defaultDeveloperID.uuidString), .text("Build"), .text("old"), .text("old"),
                    .text("openai"), .text("gpt-5.4"), .text("medium"),
                    .text(#"["read_file","write_file","edit_file","list_directory","search_text","run_shell","web_fetch"]"#),
                    .int(12), .double(0.75), .bool(true), .double(1000), .double(1000),
                ],
                on: conn
            )
            try SQLiteDatabase.execute(
                """
                INSERT INTO agents (
                    id, name, summary, system_prompt, default_vendor, default_model_id,
                    default_thinking_level, enabled_tool_ids_json, max_tool_iterations,
                    compaction_threshold_ratio, is_built_in, created_at, updated_at
                ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?);
                """,
                params: [
                    .text(AgentProfile.plannerID.uuidString), .text("Plan"), .text("old"), .text("old"),
                    .text("openai"), .text("gpt-5.4"), .text("high"),
                    .text(#"["read_file","list_directory","search_text","calendar_list_events","calendar_create_event","schedule_notification"]"#),
                    .int(8), .double(0.75), .bool(true), .double(1000), .double(1000),
                ],
                on: conn
            )
            try SQLiteDatabase.execute(
                """
                INSERT INTO agents (
                    id, name, summary, system_prompt, default_vendor, default_model_id,
                    default_thinking_level, enabled_tool_ids_json, max_tool_iterations,
                    compaction_threshold_ratio, is_built_in, created_at, updated_at
                ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?);
                """,
                params: [
                    .text(AgentProfile.keeperID.uuidString), .text("Keeper"), .text("old"), .text("old"),
                    .text("openai"), .text("gpt-5.4"), .text("low"),
                    .text(#"["read_file","write_file","list_directory","search_text","notes_list","notes_create"]"#),
                    .int(10), .double(0.75), .bool(true), .double(1000), .double(1000),
                ],
                on: conn
            )
            // Legacy tool_settings with custom user parameter & disabled flag
            try SQLiteDatabase.execute(
                "INSERT INTO tool_settings (tool_id, display_name, description, category, is_enabled, parameters_json) VALUES (?, ?, ?, ?, ?, ?);",
                params: [.text("run_shell"), .text("执行 Shell 命令"), .text("old"), .text("system"), .bool(true), .text(#"{"shellTimeoutSeconds":"45"}"#)],
                on: conn
            )
            try SQLiteDatabase.execute(
                "INSERT INTO tool_settings (tool_id, display_name, description, category, is_enabled, parameters_json) VALUES (?, ?, ?, ?, ?, ?);",
                params: [.text("write_file"), .text("写入文件"), .text("old"), .text("workspace"), .bool(false), .text("{}")],
                on: conn
            )
            try SQLiteDatabase.execute(
                "INSERT INTO tool_settings (tool_id, display_name, description, category, is_enabled, parameters_json) VALUES (?, ?, ?, ?, ?, ?);",
                params: [.text("read_file"), .text("读取文件"), .text("old"), .text("workspace"), .bool(true), .text(#"{"maxReadBytes":"131072"}"#)],
                on: conn
            )
            try SQLiteDatabase.execute(
                "INSERT INTO tool_settings (tool_id, display_name, description, category, is_enabled, parameters_json) VALUES (?, ?, ?, ?, ?, ?);",
                params: [.text("list_directory"), .text("列出目录"), .text("old"), .text("workspace"), .bool(false), .text("{}")],
                on: conn
            )
        }

        // First migration run
        try await store.seedDefaults()

        let builder = try #require(try await store.loadAgent(id: AgentProfile.defaultDeveloperID))
        #expect(builder.name == "Builder")
        #expect(builder.enabledToolIDs == ["file_read", "file_write", "file_edit", "file_search", "shell_run", "web_fetch"])

        let planner = try #require(try await store.loadAgent(id: AgentProfile.plannerID))
        #expect(planner.name == "Planner")
        #expect(planner.enabledToolIDs == ["file_read", "file_search", "calendar_list", "calendar_create", "notification_schedule"])

        let keeper = try #require(try await store.loadAgent(id: AgentProfile.keeperID))
        #expect(keeper.enabledToolIDs.contains("notes_search"))
        #expect(!keeper.enabledToolIDs.contains("read_file"))
        #expect(!keeper.enabledToolIDs.contains("list_directory"))

        let tools = try await store.listToolSettings()
        #expect(tools.count == ToolSettingItem.builtInDefaults.count)
        let toolIDs = Set(tools.map(\.toolID))
        #expect(!toolIDs.contains("read_file"))
        #expect(!toolIDs.contains("list_directory"))
        #expect(!toolIDs.contains("run_shell"))
        #expect(toolIDs.contains("notes_search"))

        let shellTool = try #require(tools.first { $0.toolID == "shell_run" })
        #expect(shellTool.parameters["shellTimeoutSeconds"] == "45")
        #expect(shellTool.parameters["maxReadBytes"] == "262144")

        let writeTool = try #require(tools.first { $0.toolID == "file_write" })
        #expect(writeTool.isEnabled == false)

        // list_directory must NOT overwrite read_file's migrated maxReadBytes / isEnabled
        let readTool = try #require(tools.first { $0.toolID == "file_read" })
        #expect(readTool.isEnabled == true)
        #expect(readTool.parameters["maxReadBytes"] == "131072")

        // Second run must be idempotent and preserve user edits (e.g., removing notes_search from Keeper)
        var editedKeeper = keeper
        editedKeeper.enabledToolIDs.remove("notes_search")
        try await store.saveAgent(editedKeeper)
        try await store.seedDefaults()
        let keeperAfterSecondSeed = try #require(try await store.loadAgent(id: AgentProfile.keeperID))
        #expect(!keeperAfterSecondSeed.enabledToolIDs.contains("notes_search"))
    }
}
