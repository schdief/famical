import Foundation

struct FamilyMember: Identifiable, Codable, Equatable {
    var id: String
    var name: String
    var color: String
    var aliases: [String]

    static let defaults = [
        FamilyMember(id: "all", name: "Alle", color: "#4A8D87", aliases: ["alle", "familie", "all"]),
        FamilyMember(id: "adrian", name: "Adrian", color: "#E38B61", aliases: ["adri"]),
        FamilyMember(id: "keno", name: "Keno", color: "#5686A5", aliases: []),
        FamilyMember(id: "papa", name: "Papa", color: "#927DB0", aliases: ["ich", "me"]),
        FamilyMember(id: "mama", name: "Mama", color: "#C86E81", aliases: ["frau", "wife"]),
        FamilyMember(id: "sienna", name: "Sienna", color: "#BD9A4C", aliases: [])
    ]
}

struct FamicalItem: Identifiable, Equatable {
    var id: String
    var title: String
    var notes: String
    var start: Date
    var end: Date
    var allDay: Bool
    var memberIDs: [String]
    var isReminder: Bool
    var isCompleted: Bool = false
    var calendarTitle: String = ""
}

enum CalendarRange: String, CaseIterable, Identifiable, Equatable {
    case sevenDays = "7 Tage"
    case threeDays = "3 Tage"
    case week = "Woche"

    var id: String { rawValue }

    func dates(around date: Date, calendar: Calendar = .famical) -> [Date] {
        let day = calendar.startOfDay(for: date)
        let start: Date
        let count: Int
        switch self {
        case .sevenDays:
            start = day
            count = 7
        case .threeDays:
            start = day
            count = 3
        case .week:
            let weekday = calendar.component(.weekday, from: day)
            let mondayOffset = (weekday + 5) % 7
            start = calendar.date(byAdding: .day, value: -mondayOffset, to: day) ?? day
            count = 7
        }
        return (0..<count).compactMap { calendar.date(byAdding: .day, value: $0, to: start) }
    }

    func window(around date: Date, calendar: Calendar = .famical) -> DateInterval? {
        guard let first = dates(around: date, calendar: calendar).first,
              let end = calendar.date(byAdding: .day, value: dates(around: date, calendar: calendar).count, to: first) else {
            return nil
        }
        return DateInterval(start: first, end: end)
    }
}

enum ReminderDueDate {
    static func resolve(_ components: DateComponents?, calendar: Calendar = .famical) -> Date? {
        guard let components,
              components.year != nil,
              components.month != nil,
              components.day != nil else {
            return nil
        }
        return calendar.date(from: components)
    }

    static func shouldInclude(_ components: DateComponents?, before windowEnd: Date,
                              showUndatedReminders: Bool, calendar: Calendar = .famical) -> Bool {
        guard let dueDate = resolve(components, calendar: calendar) else {
            return showUndatedReminders
        }
        return dueDate < windowEnd
    }
}

extension Calendar {
    static var famical: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Berlin") ?? .current
        calendar.firstWeekday = 2
        return calendar
    }
}

enum PersonMatcher {
    static func match(text: String, members: [FamilyMember], defaults: [String] = []) -> [String] {
        let value = text.lowercased()
        var matches: [String] = []
        for member in members {
            let aliases = [member.name, member.id] + member.aliases
            if aliases.contains(where: { containsToken($0, in: value) }) {
                matches.append(member.id)
            }
        }
        if matches.contains("all") { return ["all"] }
        if !matches.isEmpty { return matches }
        let validDefaults = defaults.filter { id in members.contains(where: { $0.id == id }) }
        return validDefaults.isEmpty ? ["all"] : validDefaults
    }

    private static func containsToken(_ token: String, in text: String) -> Bool {
        guard !token.isEmpty else { return false }
        let escaped = NSRegularExpression.escapedPattern(for: token)
        let pattern = "(?<![\\p{L}\\p{N}])" + escaped + "(?![\\p{L}\\p{N}])"
        guard let expression = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else {
            return false
        }
        return expression.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)) != nil
    }
}

struct TimelineBounds: Equatable {
    let startHour: Int
    let endHour: Int

    static func calculate(items: [FamicalItem], defaultStart: Int = 7, defaultEnd: Int = 20, calendar: Calendar = .famical) -> TimelineBounds {
        let timed = items.filter { !$0.allDay && !$0.isReminder }
        guard !timed.isEmpty else {
            return TimelineBounds(startHour: defaultStart, endHour: defaultEnd)
        }
        let earliest = timed.map { calendar.component(.hour, from: $0.start) }.min() ?? defaultStart
        let latest = timed.map { item -> Int in
            let end = calendar.component(.hour, from: item.end)
            return end + (calendar.component(.minute, from: item.end) > 0 ? 1 : 0)
        }.max() ?? defaultEnd
        return TimelineBounds(startHour: max(0, min(defaultStart, earliest)), endHour: min(24, max(defaultEnd, latest)))
    }
}

enum VersionComparison {
    static func isNewer(_ candidate: String, than current: String) -> Bool {
        let lhs = candidate.split(separator: ".").map { Int($0) ?? 0 }
        let rhs = current.split(separator: ".").map { Int($0) ?? 0 }
        for index in 0..<max(lhs.count, rhs.count) {
            let left = index < lhs.count ? lhs[index] : 0
            let right = index < rhs.count ? rhs[index] : 0
            if left != right { return left > right }
        }
        return false
    }
}
