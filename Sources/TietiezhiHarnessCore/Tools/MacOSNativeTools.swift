import EventKit
import Foundation
import UserNotifications

// MARK: - Sendable DTOs

public struct CalendarEventDTO: Sendable, Codable, Equatable, Identifiable {
    public var id: String, title: String, startDate: Date, endDate: Date, calendarName: String
    public var location: String?, notes: String?

    public init(id: String = UUID().uuidString, title: String, startDate: Date, endDate: Date, calendarName: String = "默认日历", location: String? = nil, notes: String? = nil) {
        self.id = id; self.title = title; self.startDate = startDate; self.endDate = endDate
        self.calendarName = calendarName; self.location = location; self.notes = notes
    }
}

public struct ReminderItemDTO: Sendable, Codable, Equatable, Identifiable {
    public var id: String, title: String, dueDate: Date?, isCompleted: Bool, listName: String
    public var notes: String?, priority: Int

    public init(id: String = UUID().uuidString, title: String, dueDate: Date? = nil, isCompleted: Bool = false, listName: String = "提醒事项", notes: String? = nil, priority: Int = 0) {
        self.id = id; self.title = title; self.dueDate = dueDate; self.isCompleted = isCompleted
        self.listName = listName; self.notes = notes; self.priority = priority
    }
}

public struct NotificationScheduleResult: Sendable, Codable, Equatable {
    public var identifier: String, title: String, scheduledFor: Date, deliveredViaSystemCenter: Bool, statusMessage: String

    public init(identifier: String, title: String, scheduledFor: Date, deliveredViaSystemCenter: Bool, statusMessage: String) {
        self.identifier = identifier; self.title = title; self.scheduledFor = scheduledFor
        self.deliveredViaSystemCenter = deliveredViaSystemCenter; self.statusMessage = statusMessage
    }
}

public enum MacOSNativeToolError: Error, LocalizedError, Sendable {
    case accessDenied(String)
    case invalidDate(String)
    case saveFailed(String)

    public var errorDescription: String? {
        switch self {
        case .accessDenied(let msg), .invalidDate(let msg), .saveFailed(let msg): return msg
        }
    }
}

// MARK: - Service Protocols

public protocol CalendarServiceProtocol: Sendable {
    func authorizationStatusDescription() async -> String
    func listEvents(start: Date, end: Date, calendarName: String?) async throws -> [CalendarEventDTO]
    func createEvent(title: String, start: Date, end: Date, notes: String?, location: String?, calendarName: String?) async throws -> CalendarEventDTO
}

public protocol ReminderServiceProtocol: Sendable {
    func authorizationStatusDescription() async -> String
    func listReminders(includeCompleted: Bool, listName: String?) async throws -> [ReminderItemDTO]
    func createReminder(title: String, dueDate: Date?, notes: String?, listName: String?, priority: Int) async throws -> ReminderItemDTO
}

public protocol NotificationServiceProtocol: Sendable {
    func availabilityDescription() async -> String
    func scheduleNotification(title: String, body: String, triggerDate: Date) async throws -> NotificationScheduleResult
}

// MARK: - Live EventKit & UserNotifications Actors

public actor EventKitCalendarService: CalendarServiceProtocol {
    private var store: EKEventStore?
    public init() {}

    public func authorizationStatusDescription() async -> String {
        switch EKEventStore.authorizationStatus(for: .event) {
        case .notDetermined: return "未请求（首次调用工具时授权）"
        case .fullAccess: return "已授予完整访问权限"
        case .writeOnly: return "仅写入权限"
        case .denied: return "已拒绝"
        case .restricted: return "受系统限制"
        @unknown default: return "未知状态"
        }
    }

    private func authorizedStore() async throws -> EKEventStore {
        let eventStore = store ?? EKEventStore()
        store = eventStore
        let status = EKEventStore.authorizationStatus(for: .event)
        if status == .fullAccess { return eventStore }
        if status == .notDetermined {
            if try await eventStore.requestFullAccessToEvents() { return eventStore }
            throw MacOSNativeToolError.accessDenied("Calendar access was not granted by the user.")
        }
        throw MacOSNativeToolError.accessDenied("Calendar access denied or restricted (status=\(status.rawValue)).")
    }

    public func listEvents(start: Date, end: Date, calendarName: String?) async throws -> [CalendarEventDTO] {
        let eventStore = try await authorizedStore()
        let calendarFilter: [EKCalendar]?
        if let name = calendarName?.trimmingCharacters(in: .whitespacesAndNewlines), !name.isEmpty {
            let matched = eventStore.calendars(for: .event).filter { $0.title.localizedCaseInsensitiveCompare(name) == .orderedSame }
            if matched.isEmpty { return [] }
            calendarFilter = matched
        } else {
            calendarFilter = nil
        }
        let predicate = eventStore.predicateForEvents(withStart: start, end: end, calendars: calendarFilter)
        return eventStore.events(matching: predicate).map { ev in
            CalendarEventDTO(
                id: ev.eventIdentifier ?? UUID().uuidString, title: ev.title ?? "(无标题)",
                startDate: ev.startDate, endDate: ev.endDate, calendarName: ev.calendar.title,
                location: ev.location, notes: ev.notes
            )
        }
    }

    public func createEvent(
        title: String, start: Date, end: Date, notes: String?, location: String?, calendarName: String?
    ) async throws -> CalendarEventDTO {
        let eventStore = try await authorizedStore()
        let event = EKEvent(eventStore: eventStore)
        event.title = title; event.startDate = start
        event.endDate = max(end, start.addingTimeInterval(300))
        event.notes = notes; event.location = location
        if let name = calendarName, !name.isEmpty,
           let matched = eventStore.calendars(for: .event).first(where: { $0.title.localizedCaseInsensitiveCompare(name) == .orderedSame && $0.allowsContentModifications }) {
            event.calendar = matched
        } else {
            event.calendar = eventStore.defaultCalendarForNewEvents
        }
        try eventStore.save(event, span: .thisEvent, commit: true)
        return CalendarEventDTO(
            id: event.eventIdentifier ?? UUID().uuidString, title: event.title ?? title,
            startDate: event.startDate, endDate: event.endDate,
            calendarName: event.calendar?.title ?? "默认日历", location: event.location, notes: event.notes
        )
    }
}

public actor EventKitReminderService: ReminderServiceProtocol {
    private var store: EKEventStore?
    public init() {}

    public func authorizationStatusDescription() async -> String {
        switch EKEventStore.authorizationStatus(for: .reminder) {
        case .notDetermined: return "未请求（首次调用工具时授权）"
        case .fullAccess: return "已授予完整访问权限"
        case .writeOnly: return "仅写入权限"
        case .denied: return "已拒绝"
        case .restricted: return "受系统限制"
        @unknown default: return "未知状态"
        }
    }

    private func authorizedStore() async throws -> EKEventStore {
        let eventStore = store ?? EKEventStore()
        store = eventStore
        let status = EKEventStore.authorizationStatus(for: .reminder)
        if status == .fullAccess { return eventStore }
        if status == .notDetermined {
            if try await eventStore.requestFullAccessToReminders() { return eventStore }
            throw MacOSNativeToolError.accessDenied("Reminders access was not granted by the user.")
        }
        throw MacOSNativeToolError.accessDenied("Reminders access denied or restricted (status=\(status.rawValue)).")
    }

    public func listReminders(includeCompleted: Bool, listName: String?) async throws -> [ReminderItemDTO] {
        let eventStore = try await authorizedStore()
        let listFilter: [EKCalendar]?
        if let name = listName?.trimmingCharacters(in: .whitespacesAndNewlines), !name.isEmpty {
            let matched = eventStore.calendars(for: .reminder).filter { $0.title.localizedCaseInsensitiveCompare(name) == .orderedSame }
            if matched.isEmpty { return [] }
            listFilter = matched
        } else {
            listFilter = nil
        }
        let predicate = eventStore.predicateForReminders(in: listFilter)
        return await withCheckedContinuation { continuation in
            eventStore.fetchReminders(matching: predicate) { reminders in
                let mapped = (reminders ?? []).compactMap { rem -> ReminderItemDTO? in
                    if !includeCompleted && rem.isCompleted { return nil }
                    let due = rem.dueDateComponents.flatMap { Calendar.current.date(from: $0) }
                    return ReminderItemDTO(
                        id: rem.calendarItemIdentifier, title: rem.title ?? "(无标题)", dueDate: due,
                        isCompleted: rem.isCompleted, listName: rem.calendar.title, notes: rem.notes, priority: rem.priority
                    )
                }
                continuation.resume(returning: mapped)
            }
        }
    }

    public func createReminder(
        title: String, dueDate: Date?, notes: String?, listName: String?, priority: Int
    ) async throws -> ReminderItemDTO {
        let eventStore = try await authorizedStore()
        let reminder = EKReminder(eventStore: eventStore)
        reminder.title = title; reminder.notes = notes; reminder.priority = max(0, min(9, priority))
        if let dueDate {
            reminder.dueDateComponents = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute], from: dueDate)
        }
        if let name = listName, !name.isEmpty,
           let matched = eventStore.calendars(for: .reminder).first(where: { $0.title.localizedCaseInsensitiveCompare(name) == .orderedSame && $0.allowsContentModifications }) {
            reminder.calendar = matched
        } else {
            reminder.calendar = eventStore.defaultCalendarForNewReminders()
        }
        try eventStore.save(reminder, commit: true)
        return ReminderItemDTO(
            id: reminder.calendarItemIdentifier, title: reminder.title ?? title, dueDate: dueDate,
            isCompleted: reminder.isCompleted, listName: reminder.calendar?.title ?? "提醒事项",
            notes: reminder.notes, priority: reminder.priority
        )
    }
}

public actor UserNotificationService: NotificationServiceProtocol {
    public init() {}

    public static var isRunningInAppBundle: Bool {
        Bundle.main.bundleURL.pathExtension.lowercased() == "app"
    }

    public func availabilityDescription() async -> String {
        guard Self.isRunningInAppBundle else {
            return "当前非 .app Bundle 环境，通知调用已安全降级"
        }
        let settings = await UNUserNotificationCenter.current().notificationSettings()
        switch settings.authorizationStatus {
        case .notDetermined: return "未请求（首次调度通知时授权）"
        case .authorized, .provisional, .ephemeral: return "已授权"
        case .denied: return "已拒绝"
        @unknown default: return "未知状态"
        }
    }

    public func scheduleNotification(title: String, body: String, triggerDate: Date) async throws -> NotificationScheduleResult {
        let identifier = UUID().uuidString
        guard Self.isRunningInAppBundle else {
            return NotificationScheduleResult(
                identifier: identifier, title: title, scheduledFor: triggerDate, deliveredViaSystemCenter: false,
                statusMessage: "Unbundled executable detected; notification recorded without calling UNUserNotificationCenter."
            )
        }
        let center = UNUserNotificationCenter.current()
        guard try await center.requestAuthorization(options: [.alert, .sound, .badge]) else {
            throw MacOSNativeToolError.accessDenied("UserNotifications authorization was denied.")
        }
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        content.sound = .default
        let trigger = UNTimeIntervalNotificationTrigger(timeInterval: max(1.0, triggerDate.timeIntervalSinceNow), repeats: false)
        try await center.add(UNNotificationRequest(identifier: identifier, content: content, trigger: trigger))
        return NotificationScheduleResult(
            identifier: identifier, title: title, scheduledFor: triggerDate, deliveredViaSystemCenter: true,
            statusMessage: "Scheduled system notification for \(MacOSDateParser.format(triggerDate))"
        )
    }
}

// MARK: - In-Memory Test Doubles

public actor MockCalendarService: CalendarServiceProtocol {
    public private(set) var events: [CalendarEventDTO]
    public init(initialEvents: [CalendarEventDTO] = []) { self.events = initialEvents }
    public func authorizationStatusDescription() async -> String { "Mock Calendar Ready" }

    public func listEvents(start: Date, end: Date, calendarName: String?) async throws -> [CalendarEventDTO] {
        events.filter { ev in
            let overlaps = ev.endDate >= start && ev.startDate <= end
            let matchesName = calendarName.map { $0.isEmpty || ev.calendarName.localizedCaseInsensitiveCompare($0) == .orderedSame } ?? true
            return overlaps && matchesName
        }
    }

    public func createEvent(
        title: String, start: Date, end: Date, notes: String?, location: String?, calendarName: String?
    ) async throws -> CalendarEventDTO {
        let dto = CalendarEventDTO(
            title: title, startDate: start, endDate: end,
            calendarName: (calendarName?.isEmpty == false ? calendarName! : "默认日历"),
            location: location, notes: notes
        )
        events.append(dto)
        return dto
    }
}

public actor MockReminderService: ReminderServiceProtocol {
    public private(set) var reminders: [ReminderItemDTO]
    public init(initialReminders: [ReminderItemDTO] = []) { self.reminders = initialReminders }
    public func authorizationStatusDescription() async -> String { "Mock Reminders Ready" }

    public func listReminders(includeCompleted: Bool, listName: String?) async throws -> [ReminderItemDTO] {
        reminders.filter { item in
            let statusOK = includeCompleted || !item.isCompleted
            let nameOK = listName.map { $0.isEmpty || item.listName.localizedCaseInsensitiveCompare($0) == .orderedSame } ?? true
            return statusOK && nameOK
        }
    }

    public func createReminder(
        title: String, dueDate: Date?, notes: String?, listName: String?, priority: Int
    ) async throws -> ReminderItemDTO {
        let dto = ReminderItemDTO(
            title: title, dueDate: dueDate, isCompleted: false,
            listName: (listName?.isEmpty == false ? listName! : "提醒事项"),
            notes: notes, priority: priority
        )
        reminders.append(dto)
        return dto
    }
}

public actor MockNotificationService: NotificationServiceProtocol {
    public private(set) var scheduled: [NotificationScheduleResult] = []
    public init() {}
    public func availabilityDescription() async -> String { "Mock Notification Ready" }

    public func scheduleNotification(title: String, body: String, triggerDate: Date) async throws -> NotificationScheduleResult {
        let res = NotificationScheduleResult(
            identifier: UUID().uuidString, title: title, scheduledFor: triggerDate,
            deliveredViaSystemCenter: true, statusMessage: "Mock scheduled: \(body)"
        )
        scheduled.append(res)
        return res
    }
}

// MARK: - Tool Implementations

enum MacOSDateParser {
    static func parse(_ raw: String) -> Date? {
        let withFrac = ISO8601DateFormatter()
        withFrac.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let d = withFrac.date(from: raw) { return d }
        let standard = ISO8601DateFormatter()
        standard.formatOptions = [.withInternetDateTime]
        if let d = standard.date(from: raw) { return d }
        let df = DateFormatter()
        df.locale = Locale(identifier: "en_US_POSIX")
        df.dateFormat = "yyyy-MM-dd HH:mm"
        return df.date(from: raw)
    }

    static func format(_ date: Date) -> String {
        let fmt = ISO8601DateFormatter()
        fmt.formatOptions = [.withInternetDateTime]
        return fmt.string(from: date)
    }
}

public struct CalendarListEventsTool: HarnessTool, Sendable {
    public let id = "calendar_list_events"
    public let name = "calendar_list_events"
    public let description = "查询 macOS 日历中指定时间段内的行程事件。"
    public let parametersJSONSchema: [String: JSONValue] = [
        "type": .string("object"),
        "properties": .object([
            "start_iso": .object(["type": .string("string")]),
            "end_iso": .object(["type": .string("string")]),
            "calendar_name": .object(["type": .string("string")]),
        ]),
        "required": .array([.string("start_iso"), .string("end_iso")]),
    ]
    private let service: any CalendarServiceProtocol
    public init(service: any CalendarServiceProtocol) { self.service = service }

    public func execute(argumentsJSON: String, context: ToolExecutionContext) async -> ToolResult {
        let start = Date()
        guard let args = WorkspaceToolHelper.parseArguments(argumentsJSON),
              let startDate = WorkspaceToolHelper.stringArg(args, "start_iso").flatMap(MacOSDateParser.parse),
              let endDate = WorkspaceToolHelper.stringArg(args, "end_iso").flatMap(MacOSDateParser.parse) else {
            return ToolResult(output: "Invalid arguments: valid ISO8601 'start_iso' and 'end_iso' are required.", isError: true, durationMs: WorkspaceToolHelper.elapsedMs(since: start))
        }
        let defaultCal = context.stringParameter("defaultCalendarName", for: id)
        let calName = WorkspaceToolHelper.stringArg(args, "calendar_name") ?? (defaultCal.isEmpty ? nil : defaultCal)
        do {
            let events = try await service.listEvents(start: startDate, end: endDate, calendarName: calName)
            if events.isEmpty {
                return ToolResult(output: "No calendar events found in the requested window.", isError: false, durationMs: WorkspaceToolHelper.elapsedMs(since: start))
            }
            let lines = events.map { "- [\($0.calendarName)] \($0.title) (\(MacOSDateParser.format($0.startDate)) ~ \(MacOSDateParser.format($0.endDate)))\($0.location.map { " @ \($0)" } ?? "")" }
            return ToolResult(output: lines.joined(separator: "\n"), isError: false, durationMs: WorkspaceToolHelper.elapsedMs(since: start))
        } catch {
            return ToolResult(output: "Calendar list failed: \(error.localizedDescription)", isError: true, durationMs: WorkspaceToolHelper.elapsedMs(since: start))
        }
    }
}

public struct CalendarCreateEventTool: HarnessTool, Sendable {
    public let id = "calendar_create_event"
    public let name = "calendar_create_event"
    public let description = "向 macOS 日历创建新的行程事件。"
    public let parametersJSONSchema: [String: JSONValue] = [
        "type": .string("object"),
        "properties": .object([
            "title": .object(["type": .string("string")]),
            "start_iso": .object(["type": .string("string")]),
            "end_iso": .object(["type": .string("string")]),
            "notes": .object(["type": .string("string")]),
            "location": .object(["type": .string("string")]),
            "calendar_name": .object(["type": .string("string")]),
        ]),
        "required": .array([.string("title"), .string("start_iso"), .string("end_iso")]),
    ]
    private let service: any CalendarServiceProtocol
    public init(service: any CalendarServiceProtocol) { self.service = service }

    public func execute(argumentsJSON: String, context: ToolExecutionContext) async -> ToolResult {
        let start = Date()
        guard let args = WorkspaceToolHelper.parseArguments(argumentsJSON),
              let title = WorkspaceToolHelper.stringArg(args, "title"), !title.isEmpty,
              let startDate = WorkspaceToolHelper.stringArg(args, "start_iso").flatMap(MacOSDateParser.parse),
              let endDate = WorkspaceToolHelper.stringArg(args, "end_iso").flatMap(MacOSDateParser.parse) else {
            return ToolResult(output: "Invalid arguments: 'title', 'start_iso', and 'end_iso' are required.", isError: true, durationMs: WorkspaceToolHelper.elapsedMs(since: start))
        }
        let defaultCal = context.stringParameter("defaultCalendarName", for: id)
        let calName = WorkspaceToolHelper.stringArg(args, "calendar_name") ?? (defaultCal.isEmpty ? nil : defaultCal)
        do {
            let created = try await service.createEvent(
                title: title, start: startDate, end: endDate,
                notes: WorkspaceToolHelper.stringArg(args, "notes"),
                location: WorkspaceToolHelper.stringArg(args, "location"),
                calendarName: calName
            )
            return ToolResult(output: "Created calendar event '\(created.title)' in [\(created.calendarName)] at \(MacOSDateParser.format(created.startDate))", isError: false, durationMs: WorkspaceToolHelper.elapsedMs(since: start))
        } catch {
            return ToolResult(output: "Calendar create failed: \(error.localizedDescription)", isError: true, durationMs: WorkspaceToolHelper.elapsedMs(since: start))
        }
    }
}

public struct RemindersListTool: HarnessTool, Sendable {
    public let id = "reminders_list"
    public let name = "reminders_list"
    public let description = "列出 macOS 提醒事项列表中的条目。"
    public let parametersJSONSchema: [String: JSONValue] = [
        "type": .string("object"),
        "properties": .object(["include_completed": .object(["type": .string("boolean")]), "list_name": .object(["type": .string("string")])]),
    ]
    private let service: any ReminderServiceProtocol
    public init(service: any ReminderServiceProtocol) { self.service = service }

    public func execute(argumentsJSON: String, context: ToolExecutionContext) async -> ToolResult {
        let start = Date()
        guard let args = WorkspaceToolHelper.parseArguments(argumentsJSON) else {
            return ToolResult(output: "Invalid JSON arguments.", isError: true, durationMs: WorkspaceToolHelper.elapsedMs(since: start))
        }
        let includeCompleted = WorkspaceToolHelper.boolArg(args, "include_completed") ?? false
        let defaultList = context.stringParameter("defaultReminderList", for: id)
        let listName = WorkspaceToolHelper.stringArg(args, "list_name") ?? (defaultList.isEmpty ? nil : defaultList)
        do {
            let items = try await service.listReminders(includeCompleted: includeCompleted, listName: listName)
            if items.isEmpty { return ToolResult(output: "No reminders found.", isError: false, durationMs: WorkspaceToolHelper.elapsedMs(since: start)) }
            let lines = items.map { "\($0.isCompleted ? "[x]" : "[ ]") [\($0.listName)] \($0.title)\($0.dueDate.map { " (due: \(MacOSDateParser.format($0)))" } ?? "")" }
            return ToolResult(output: lines.joined(separator: "\n"), isError: false, durationMs: WorkspaceToolHelper.elapsedMs(since: start))
        } catch {
            return ToolResult(output: "Reminders list failed: \(error.localizedDescription)", isError: true, durationMs: WorkspaceToolHelper.elapsedMs(since: start))
        }
    }
}

public struct RemindersCreateTool: HarnessTool, Sendable {
    public let id = "reminders_create"
    public let name = "reminders_create"
    public let description = "创建新的 macOS 提醒事项。"
    public let parametersJSONSchema: [String: JSONValue] = [
        "type": .string("object"),
        "properties": .object([
            "title": .object(["type": .string("string")]), "due_iso": .object(["type": .string("string")]),
            "notes": .object(["type": .string("string")]), "list_name": .object(["type": .string("string")]),
            "priority": .object(["type": .string("integer")]),
        ]),
        "required": .array([.string("title")]),
    ]
    private let service: any ReminderServiceProtocol
    public init(service: any ReminderServiceProtocol) { self.service = service }

    public func execute(argumentsJSON: String, context: ToolExecutionContext) async -> ToolResult {
        let start = Date()
        guard let args = WorkspaceToolHelper.parseArguments(argumentsJSON),
              let title = WorkspaceToolHelper.stringArg(args, "title"), !title.isEmpty else {
            return ToolResult(output: "Invalid arguments: 'title' is required.", isError: true, durationMs: WorkspaceToolHelper.elapsedMs(since: start))
        }
        let dueDate = WorkspaceToolHelper.stringArg(args, "due_iso").flatMap(MacOSDateParser.parse)
        let defaultList = context.stringParameter("defaultReminderList", for: id)
        let listName = WorkspaceToolHelper.stringArg(args, "list_name") ?? (defaultList.isEmpty ? nil : defaultList)
        let priority = WorkspaceToolHelper.intArg(args, "priority") ?? 0
        do {
            let created = try await service.createReminder(title: title, dueDate: dueDate, notes: WorkspaceToolHelper.stringArg(args, "notes"), listName: listName, priority: priority)
            return ToolResult(output: "Created reminder '\(created.title)' in [\(created.listName)]", isError: false, durationMs: WorkspaceToolHelper.elapsedMs(since: start))
        } catch {
            return ToolResult(output: "Reminder create failed: \(error.localizedDescription)", isError: true, durationMs: WorkspaceToolHelper.elapsedMs(since: start))
        }
    }
}

public struct ScheduleNotificationTool: HarnessTool, Sendable {
    public let id = "schedule_notification"
    public let name = "schedule_notification"
    public let description = "调度 macOS 本地通知或倒计时提醒。"
    public let parametersJSONSchema: [String: JSONValue] = [
        "type": .string("object"),
        "properties": .object([
            "title": .object(["type": .string("string")]), "body": .object(["type": .string("string")]),
            "delay_seconds": .object(["type": .string("integer")]), "trigger_iso": .object(["type": .string("string")]),
        ]),
        "required": .array([.string("title"), .string("body")]),
    ]
    private let service: any NotificationServiceProtocol
    public init(service: any NotificationServiceProtocol) { self.service = service }

    public func execute(argumentsJSON: String, context: ToolExecutionContext) async -> ToolResult {
        let start = Date()
        guard let args = WorkspaceToolHelper.parseArguments(argumentsJSON),
              let title = WorkspaceToolHelper.stringArg(args, "title"), !title.isEmpty,
              let body = WorkspaceToolHelper.stringArg(args, "body") else {
            return ToolResult(output: "Invalid arguments: 'title' and 'body' are required.", isError: true, durationMs: WorkspaceToolHelper.elapsedMs(since: start))
        }
        let triggerDate = WorkspaceToolHelper.stringArg(args, "trigger_iso").flatMap(MacOSDateParser.parse)
            ?? Date().addingTimeInterval(TimeInterval(max(1, WorkspaceToolHelper.intArg(args, "delay_seconds") ?? 5)))
        do {
            let result = try await service.scheduleNotification(title: title, body: body, triggerDate: triggerDate)
            return ToolResult(output: result.statusMessage, isError: false, durationMs: WorkspaceToolHelper.elapsedMs(since: start))
        } catch {
            return ToolResult(output: "Notification scheduling failed: \(error.localizedDescription)", isError: true, durationMs: WorkspaceToolHelper.elapsedMs(since: start))
        }
    }
}
