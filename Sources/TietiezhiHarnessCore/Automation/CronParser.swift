import Foundation

public enum CronParseError: Error, LocalizedError, Sendable, Equatable {
    case invalidFieldCount(Int)
    case invalidField(field: String, value: String)
    case outOfRange(field: String, value: Int, allowed: ClosedRange<Int>)
    case invalidStep(field: String, step: String)
    case invalidScheduleParameter(String)
    case nextOccurrenceNotFound

    public var errorDescription: String? {
        switch self {
        case .invalidFieldCount(let count):
            return "Cron expression must have 5 fields, got \(count)."
        case .invalidField(let field, let value):
            return "Invalid cron syntax in \(field): '\(value)'."
        case .outOfRange(let field, let value, let allowed):
            return "Cron value \(value) in \(field) is outside \(allowed.lowerBound)...\(allowed.upperBound)."
        case .invalidStep(let field, let step):
            return "Invalid cron step '\(step)' in \(field)."
        case .invalidScheduleParameter(let msg):
            return "Invalid schedule parameter: \(msg)"
        case .nextOccurrenceNotFound:
            return "No matching cron date found within search horizon."
        }
    }
}

public struct CronScheduleSpec: Sendable, Equatable {
    public let minutes: Set<Int>
    public let hours: Set<Int>
    public let daysOfMonth: Set<Int>
    public let months: Set<Int>
    public let daysOfWeek: Set<Int> // 0 = Sunday ... 6 = Saturday
    public let isDayOfMonthWildcard: Bool
    public let isDayOfWeekWildcard: Bool

    public func matches(components: DateComponents) -> Bool {
        guard let minute = components.minute,
              let hour = components.hour,
              let day = components.day,
              let month = components.month,
              let calendarWeekday = components.weekday else {
            return false
        }
        guard minutes.contains(minute), hours.contains(hour), months.contains(month) else {
            return false
        }
        return matchesDay(day: day, weekday: calendarWeekday)
    }

    public func matchesDay(day: Int, weekday calendarWeekday: Int) -> Bool {
        let cronWeekday = calendarWeekday - 1 // Calendar: 1=Sun...7=Sat -> Cron: 0=Sun...6=Sat
        if !isDayOfMonthWildcard && !isDayOfWeekWildcard {
            return daysOfMonth.contains(day) || daysOfWeek.contains(cronWeekday)
        }
        return daysOfMonth.contains(day) && daysOfWeek.contains(cronWeekday)
    }
}

public enum CronParser {
    private static let maxDaysByMonth: [Int: Int] = [
        1: 31, 2: 29, 3: 31, 4: 30, 5: 31, 6: 30,
        7: 31, 8: 31, 9: 30, 10: 31, 11: 30, 12: 31,
    ]

    public static func parse(_ expression: String) throws -> CronScheduleSpec {
        let fields = expression
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .split(whereSeparator: \.isWhitespace)
            .map(String.init)
        guard fields.count == 5 else {
            throw CronParseError.invalidFieldCount(fields.count)
        }

        let minutes = try parseField(fields[0], name: "minute", range: 0...59)
        let hours = try parseField(fields[1], name: "hour", range: 0...23)
        let daysOfMonth = try parseField(fields[2], name: "dayOfMonth", range: 1...31)
        let months = try parseField(fields[3], name: "month", range: 1...12)
        let rawDaysOfWeek = try parseField(fields[4], name: "dayOfWeek", range: 0...7)
        let daysOfWeek = Set(rawDaysOfWeek.map { $0 == 7 ? 0 : $0 })

        let spec = CronScheduleSpec(
            minutes: minutes,
            hours: hours,
            daysOfMonth: daysOfMonth,
            months: months,
            daysOfWeek: daysOfWeek,
            isDayOfMonthWildcard: fields[2] == "*",
            isDayOfWeekWildcard: fields[4] == "*"
        )

        if spec.isDayOfWeekWildcard {
            let hasValidDate = spec.months.contains { month in
                let maxDay = maxDaysByMonth[month] ?? 31
                return spec.daysOfMonth.contains { $0 <= maxDay }
            }
            guard hasValidDate else {
                throw CronParseError.invalidScheduleParameter("Impossible month and day-of-month combination.")
            }
        }
        return spec
    }

    public static func validate(schedule: AutomationSchedule) throws {
        switch schedule {
        case .interval(let seconds):
            guard seconds >= 1 else {
                throw CronParseError.invalidScheduleParameter("Interval seconds must be >= 1.")
            }
        case .daily(let hour, let minute):
            guard (0...23).contains(hour), (0...59).contains(minute) else {
                throw CronParseError.invalidScheduleParameter("Daily hour/minute out of range.")
            }
        case .weekly(let weekday, let hour, let minute):
            guard (1...7).contains(weekday), (0...23).contains(hour), (0...59).contains(minute) else {
                throw CronParseError.invalidScheduleParameter("Weekly weekday/hour/minute out of range.")
            }
        case .cron(let expression):
            _ = try parse(expression)
        }
    }

    public static func nextDate(
        after now: Date,
        schedule: AutomationSchedule,
        calendar: Calendar = .current
    ) throws -> Date {
        switch schedule {
        case .interval(let seconds):
            let clamped = max(1, seconds)
            return now.addingTimeInterval(TimeInterval(clamped))

        case .daily(let hour, let minute):
            guard (0...23).contains(hour), (0...59).contains(minute) else {
                throw CronParseError.invalidScheduleParameter("Daily hour/minute out of range.")
            }
            var comps = calendar.dateComponents([.year, .month, .day], from: now)
            comps.hour = hour
            comps.minute = minute
            comps.second = 0
            if let candidate = calendar.date(from: comps), candidate > now {
                return candidate
            }
            guard let tomorrow = calendar.date(byAdding: .day, value: 1, to: now) else {
                throw CronParseError.nextOccurrenceNotFound
            }
            var nextComps = calendar.dateComponents([.year, .month, .day], from: tomorrow)
            nextComps.hour = hour
            nextComps.minute = minute
            nextComps.second = 0
            guard let next = calendar.date(from: nextComps), next > now else {
                throw CronParseError.nextOccurrenceNotFound
            }
            return next

        case .weekly(let weekday, let hour, let minute):
            guard (1...7).contains(weekday), (0...23).contains(hour), (0...59).contains(minute) else {
                throw CronParseError.invalidScheduleParameter("Weekly weekday/hour/minute out of range.")
            }
            let targetComps = DateComponents(hour: hour, minute: minute, second: 0, weekday: weekday)
            guard let next = calendar.nextDate(
                after: now,
                matching: targetComps,
                matchingPolicy: .nextTime,
                repeatedTimePolicy: .first,
                direction: .forward
            ), next > now else {
                throw CronParseError.nextOccurrenceNotFound
            }
            return next

        case .cron(let expression):
            let spec = try parse(expression)
            return try nextCronDate(after: now, spec: spec, calendar: calendar)
        }
    }

    private static func nextCronDate(
        after now: Date,
        spec: CronScheduleSpec,
        calendar: Calendar
    ) throws -> Date {
        let nowSecs = calendar.dateComponents([.year, .month, .day, .hour, .minute], from: now)
        guard let flooredMinute = calendar.date(from: nowSecs),
              var candidate = calendar.date(byAdding: .minute, value: 1, to: flooredMinute),
              let searchLimit = calendar.date(byAdding: .year, value: 8, to: now) else {
            throw CronParseError.nextOccurrenceNotFound
        }

        let maxIterations = 50_000
        var iterations = 0
        while candidate <= searchLimit && iterations < maxIterations {
            iterations += 1
            let comps = calendar.dateComponents([.year, .month, .day, .hour, .minute, .weekday], from: candidate)
            if spec.matches(components: comps), candidate > now {
                return candidate
            }

            if let month = comps.month, !spec.months.contains(month) {
                var mc = calendar.dateComponents([.year, .month], from: candidate)
                mc.day = 1
                mc.hour = 0
                mc.minute = 0
                if let monthStart = calendar.date(from: mc),
                   let nextMonth = calendar.date(byAdding: .month, value: 1, to: monthStart) {
                    candidate = nextMonth
                    continue
                }
            }

            if let day = comps.day, let weekday = comps.weekday, !spec.matchesDay(day: day, weekday: weekday) {
                if let nextDay = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: candidate)) {
                    candidate = nextDay
                    continue
                }
            }

            if let hour = comps.hour, !spec.hours.contains(hour) {
                var hc = calendar.dateComponents([.year, .month, .day, .hour], from: candidate)
                hc.minute = 0
                if let hourStart = calendar.date(from: hc),
                   let nextHour = calendar.date(byAdding: .hour, value: 1, to: hourStart) {
                    candidate = nextHour
                    continue
                }
            }

            guard let stepped = calendar.date(byAdding: .minute, value: 1, to: candidate) else {
                break
            }
            candidate = stepped
        }
        throw CronParseError.nextOccurrenceNotFound
    }

    private static func parseField(_ raw: String, name: String, range: ClosedRange<Int>) throws -> Set<Int> {
        var result: Set<Int> = []
        let segments = raw.split(separator: ",", omittingEmptySubsequences: false).map(String.init)
        for segment in segments {
            guard !segment.isEmpty else {
                throw CronParseError.invalidField(field: name, value: raw)
            }
            let stepParts = segment.split(separator: "/", maxSplits: 1, omittingEmptySubsequences: false).map(String.init)
            let basePart = stepParts[0]
            let step: Int
            if stepParts.count == 2 {
                guard let parsedStep = Int(stepParts[1]), parsedStep > 0 else {
                    throw CronParseError.invalidStep(field: name, step: stepParts[1])
                }
                step = parsedStep
            } else {
                step = 1
            }

            if basePart == "*" {
                var v = range.lowerBound
                while v <= range.upperBound {
                    result.insert(v)
                    v += step
                }
            } else if basePart.contains("-") {
                let bounds = basePart.split(separator: "-", maxSplits: 1, omittingEmptySubsequences: false).map(String.init)
                guard bounds.count == 2, let start = Int(bounds[0]), let end = Int(bounds[1]), start <= end else {
                    throw CronParseError.invalidField(field: name, value: segment)
                }
                guard range.contains(start) else {
                    throw CronParseError.outOfRange(field: name, value: start, allowed: range)
                }
                guard range.contains(end) else {
                    throw CronParseError.outOfRange(field: name, value: end, allowed: range)
                }
                var v = start
                while v <= end {
                    result.insert(v)
                    v += step
                }
            } else {
                guard let exact = Int(basePart) else {
                    throw CronParseError.invalidField(field: name, value: segment)
                }
                guard range.contains(exact) else {
                    throw CronParseError.outOfRange(field: name, value: exact, allowed: range)
                }
                if stepParts.count == 2 {
                    var v = exact
                    while v <= range.upperBound {
                        result.insert(v)
                        v += step
                    }
                } else {
                    result.insert(exact)
                }
            }
        }
        guard !result.isEmpty else {
            throw CronParseError.invalidField(field: name, value: raw)
        }
        return result
    }
}
