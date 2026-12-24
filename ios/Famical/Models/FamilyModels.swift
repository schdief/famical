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
        FamilyMember(id: "papa", name: "Papa", color: "#927DB0", aliases: ["ich", "me", "mir"]),
        FamilyMember(id: "mama", name: "Mama", color: "#C86E81", aliases: ["frau", "wife"]),
        FamilyMember(id: "sienna", name: "Sienna", color: "#BD9A4C", aliases: [])
    ]
}

enum SpecialOccasion: Equatable {
    enum WasteBin: String {
        case unspecified = "Mülltonne"
        case blue = "Blaue Tonne"
        case yellow = "Gelbe Tonne"
        case black = "Restabfalltonne"
    }

    case christmas
    case nikolaus
    case advent
    case easter
    case halloween
    case newYear
    case carnival
    case birthday
    case vacation
    case schoolBreak
    case wasteBin(WasteBin)

    var priority: Int {
        switch self {
        case .christmas: return 0
        case .nikolaus: return 1
        case .easter: return 2
        case .halloween: return 3
        case .newYear: return 4
        case .carnival: return 5
        case .birthday: return 6
        case .advent: return 7
        case .vacation: return 8
        case .schoolBreak: return 9
        case .wasteBin(let bin): return bin == .unspecified ? 11 : 10
        }
    }

    var emoji: String {
        switch self {
        case .christmas: return "🎄"
        case .nikolaus: return "🎅"
        case .advent: return "🕯️"
        case .easter: return "🐣"
        case .halloween: return "🎃"
        case .newYear: return "🎆"
        case .carnival: return "🎭"
        case .birthday: return "🎂"
        case .vacation: return "🏖️"
        case .schoolBreak: return "🎒"
        case .wasteBin: return "🗑️"
        }
    }

    var title: String {
        switch self {
        case .christmas: return "Weihnachten"
        case .nikolaus: return "Nikolaus"
        case .advent: return "Advent"
        case .easter: return "Ostern"
        case .halloween: return "Halloween"
        case .newYear: return "Silvester & Neujahr"
        case .carnival: return "Karneval"
        case .birthday: return "Geburtstag"
        case .vacation: return "Urlaub"
        case .schoolBreak: return "Ferien"
        case .wasteBin: return "Müllabfuhr"
        }
    }

    var symbol: String {
        switch self {
        case .christmas, .nikolaus, .advent: return "snowflake"
        case .easter, .vacation, .schoolBreak: return "sun.max.fill"
        case .halloween, .carnival: return "sparkles"
        case .newYear: return "star.fill"
        case .birthday: return "gift.fill"
        case .wasteBin: return "trash.fill"
        }
    }

    static func detect(title: String, calendarTitle: String = "", isReminder: Bool = false) -> SpecialOccasion? {
        let matches = [normalize(title), normalize(calendarTitle)]
            .compactMap { detectNormalized($0, isReminder: isReminder) }
        return matches.min { $0.priority < $1.priority }
    }

    static func primary(from items: [FamicalItem]) -> SpecialOccasion? {
        items.compactMap(\.specialOccasion).min { $0.priority < $1.priority }
    }

    private static func normalize(_ value: String) -> String {
        value.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "de_DE"))
    }

    private static func detectNormalized(_ value: String, isReminder: Bool) -> SpecialOccasion? {
        guard !value.isEmpty else { return nil }
        if let bin = detectWasteBin(in: value) { return .wasteBin(bin) }
        guard !isReminder else { return nil }
        if containsAny(value, ["weihnachtsferien", "osterferien"]) { return .schoolBreak }
        if containsAny(value, ["weihnacht", "heiligabend", "christkind", "christmas"]) { return .christmas }
        if containsAny(value, ["nikolaus", "krampus"]) { return .nikolaus }
        if containsAny(value, ["ostern", "oster", "karfreitag", "grundonnerstag", "palmsonntag", "easter"]) { return .easter }
        if containsAny(value, ["halloween", "kurbis", "trick or treat"]) { return .halloween }
        if containsAny(value, ["silvester", "neujahr", "new year"]) { return .newYear }
        if containsAny(value, ["karneval", "fasching", "fastnacht", "rosenmontag"]) { return .carnival }
        if containsAny(value, ["geburtstag", "birthday"]) { return .birthday }
        if containsAny(value, ["advent"]) { return .advent }
        if containsAny(value, ["urlaub", "reise", "vacation"]) { return .vacation }
        if containsAny(value, ["ferien", "schulfrei"]) { return .schoolBreak }
        return nil
    }

    private static func detectWasteBin(in value: String) -> WasteBin? {
        guard value.contains("tonne") else { return nil }
        let words = value.split { !$0.isLetter && !$0.isNumber }
        let names: [Substring] = ["tonne", "tonnen", "mulltonne", "mulltonnen"]
        var fallback: WasteBin?
        for (index, word) in words.enumerated() {
            if word == "restabfalltonne" || word == "restabfalltonnen" { return .black }
            guard names.contains(word) else { continue }
            switch words[..<index].last {
            case "blaue", "blauen": return .blue
            case "gelbe", "gelben": return .yellow
            case "schwarze", "schwarzen": return .black
            default: fallback = .unspecified
            }
        }
        return fallback
    }

    private static func containsAny(_ value: String, _ keywords: [String]) -> Bool {
        keywords.contains { value.contains($0) }
    }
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

    var specialOccasion: SpecialOccasion? {
        SpecialOccasion.detect(title: title, calendarTitle: calendarTitle, isReminder: isReminder)
    }

    var isBirthday: Bool { specialOccasion == .birthday }

    var isMultiDay: Bool {
        let effectiveEnd = end > start ? end.addingTimeInterval(-1) : start
        return !Calendar.famical.isDate(start, inSameDayAs: effectiveEnd)
    }

    func occurs(on day: Date, calendar: Calendar = .famical) -> Bool {
        let dayStart = calendar.startOfDay(for: day)
        guard let dayEnd = calendar.date(byAdding: .day, value: 1, to: dayStart) else {
            return false
        }
        guard end > start else {
            return calendar.isDate(start, inSameDayAs: day)
        }
        return start < dayEnd && end > dayStart
    }

    func multiDayProgress(on day: Date, calendar: Calendar = .famical) -> (dayIndex: Int, totalDays: Int)? {
        guard isMultiDay, occurs(on: day, calendar: calendar) else { return nil }
        let effectiveEnd = end > start ? end.addingTimeInterval(-1) : start
        let firstDay = calendar.startOfDay(for: start)
        let lastDay = calendar.startOfDay(for: effectiveEnd)
        let requestedDay = calendar.startOfDay(for: day)
        guard let totalDays = calendar.dateComponents([.day], from: firstDay, to: lastDay).day,
              let dayIndex = calendar.dateComponents([.day], from: firstDay, to: requestedDay).day else {
            return nil
        }
        return (dayIndex + 1, totalDays + 1)
    }

    func isPast(at now: Date, calendar: Calendar = .famical) -> Bool {
        guard !isReminder else { return false }
        if isBirthday || allDay {
            let effectiveEnd = end > start ? end.addingTimeInterval(-1) : start
            return calendar.startOfDay(for: effectiveEnd) < calendar.startOfDay(for: now)
        }
        if end <= start {
            return start < now
        }
        return end <= now
    }

    func isBeforeNowDivider(at now: Date, calendar: Calendar = .famical) -> Bool {
        if isReminder {
            return !allDay && start < now
        }
        return isPast(at: now, calendar: calendar)
    }
}

struct PersonFilterSelection: Equatable {
    private(set) var isAll = true
    private(set) var memberIDs: Set<String> = []

    static var all: PersonFilterSelection { PersonFilterSelection() }
    static var none: PersonFilterSelection { PersonFilterSelection(isAll: false, memberIDs: []) }

    private init(isAll: Bool = true, memberIDs: Set<String> = []) {
        self.isAll = isAll
        self.memberIDs = memberIDs
    }

    mutating func toggleAll() {
        if isAll {
            isAll = false
            memberIDs = []
        } else {
            isAll = true
            memberIDs = []
        }
    }

    mutating func selectAll() {
        isAll = true
        memberIDs = []
    }

    mutating func selectNone() {
        isAll = false
        memberIDs = []
    }

    mutating func toggleMember(_ id: String, availableMemberIDs: Set<String>) {
        guard id != "all", availableMemberIDs.contains(id) else { return }
        if isAll {
            isAll = false
            memberIDs = [id]
        } else if memberIDs.contains(id) {
            memberIDs.remove(id)
        } else {
            memberIDs.insert(id)
        }
    }

    func matches(memberIDs itemMemberIDs: [String]) -> Bool {
        isAll || !memberIDs.isDisjoint(with: itemMemberIDs)
    }

    func pruned(to availableMemberIDs: Set<String>) -> PersonFilterSelection {
        guard !isAll else { return self }
        return PersonFilterSelection(isAll: false, memberIDs: memberIDs.intersection(availableMemberIDs))
    }
}

enum ItemTypeFilter: String, CaseIterable, Identifiable {
    case both = "Beides"
    case events = "Termine"
    case reminders = "Erinnerungen"

    var id: String { rawValue }

    func matches(isReminder: Bool) -> Bool {
        switch self {
        case .both: return true
        case .events: return !isReminder
        case .reminders: return isReminder
        }
    }
}

enum CalendarRange: String, CaseIterable, Identifiable, Equatable {
    case sevenDays = "7 Tage"
    case threeDays = "3 Tage"
    case week = "Woche"

    var id: String { rawValue }

    func dates(around date: Date, calendar: Calendar = .famical) -> [Date] {
        let day = calendar.startOfDay(for: date)
        let start: Date
        switch self {
        case .sevenDays:
            start = day
        case .threeDays:
            start = day
        case .week:
            let weekday = calendar.component(.weekday, from: day)
            let mondayOffset = (weekday + 5) % 7
            start = calendar.date(byAdding: .day, value: -mondayOffset, to: day) ?? day
        }
        return (0..<14).compactMap { calendar.date(byAdding: .day, value: $0, to: start) }
    }

    func window(around date: Date, calendar: Calendar = .famical) -> DateInterval? {
        guard let first = dates(around: date, calendar: calendar).first,
              let end = calendar.date(byAdding: .day, value: dates(around: date, calendar: calendar).count, to: first) else {
            return nil
        }
        return DateInterval(start: first, end: end)
    }
}

enum CalendarColumnLayout {
    static func widths(for dates: [Date], range: CalendarRange, availableWidth: CGFloat,
                       today: Date, minimumRegularWidth: CGFloat = 134,
                       emphasizedMinimumWidth: CGFloat = 190,
                       calendar: Calendar = .famical) -> [CGFloat] {
        guard !dates.isEmpty else { return [] }
        let pageSize = range == .threeDays ? 3 : 7
        let width = max(0, availableWidth)
        if range == .threeDays {
            return Array(repeating: width / CGFloat(pageSize), count: dates.count)
        }

        var result = Array(repeating: CGFloat.zero, count: dates.count)
        for pageStart in stride(from: 0, to: dates.count, by: pageSize) {
            let pageEnd = min(pageStart + pageSize, dates.count)
            let pageCount = pageEnd - pageStart
            let pageIndices = pageStart..<pageEnd
            let todayIndex = pageIndices.first { calendar.isDate(dates[$0], inSameDayAs: today) }
            if let todayIndex {
                let emphasizedWidth = max(emphasizedMinimumWidth, width * 0.19)
                let regularWidth = max(minimumRegularWidth,
                                       (width - emphasizedWidth) / CGFloat(max(1, pageCount - 1)))
                for index in pageIndices {
                    result[index] = index == todayIndex ? emphasizedWidth : regularWidth
                }
            } else {
                let regularWidth = max(minimumRegularWidth, width / CGFloat(pageCount))
                for index in pageIndices {
                    result[index] = regularWidth
                }
            }
        }
        return result
    }
}

enum ShoppingBudget: Equatable {
    case missing
    case multiple
    case invalidAmount
    case balance(Decimal, updatedAt: Date?)

    enum Status: Equatable { case available, low, exhausted, stale, unavailable }

    init(notes: String, updatedAt: Date?) {
        var number = notes.trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "−", with: "-")
            .replacingOccurrences(of: #"\s*(€|EUR)$"#, with: "", options: [.regularExpression, .caseInsensitive])
        if number.range(of: #"^[+-]?[0-9]{1,3}(\.[0-9]{3})+,[0-9]{1,2}$"#, options: .regularExpression) != nil {
            number.removeAll { $0 == "." }
        }
        number = number.replacingOccurrences(of: ",", with: ".")
        guard number.range(of: #"^[+-]?[0-9]+(\.[0-9]{1,2})?$"#, options: .regularExpression) != nil,
              let amount = Decimal(string: number, locale: Locale(identifier: "en_US_POSIX")) else {
            self = .invalidAmount
            return
        }
        self = .balance(amount, updatedAt: updatedAt)
    }

    func status(at now: Date) -> Status {
        guard case let .balance(amount, updatedAt) = self, let updatedAt else { return .unavailable }
        if now.timeIntervalSince(updatedAt) > 30 * 60 * 60 { return .stale }
        if amount <= 0 { return .exhausted }
        return amount <= 50 ? .low : .available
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
        let matches = matchedIDs(text: text, members: members)
        if matches.contains("all") { return ["all"] }
        let validDefaults = defaults.filter { id in members.contains(where: { $0.id == id }) }
        if !matches.isEmpty {
            let combined = Set(matches + validDefaults.filter { $0 != "all" })
            return members.map(\.id).filter { combined.contains($0) && $0 != "all" }
        }
        return validDefaults.isEmpty ? ["all"] : members.map(\.id).filter { validDefaults.contains($0) }
    }

    static func matchedIDs(text: String, members: [FamilyMember]) -> [String] {
        let value = text.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !value.isEmpty else { return [] }
        let matches = members.compactMap { member -> String? in
            let aliases = [member.name, member.id] + member.aliases
            return aliases.contains(where: { containsToken($0, in: value) }) ? member.id : nil
        }
        if matches.contains("all") { return ["all"] }
        return members.map(\.id).filter { matches.contains($0) && $0 != "all" }
    }

    private static func containsToken(_ token: String, in text: String) -> Bool {
        let normalizedToken = token.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !normalizedToken.isEmpty else { return false }
        var searchStart = text.startIndex
        while searchStart < text.endIndex,
              let range = text.range(of: normalizedToken, range: searchStart..<text.endIndex) {
            let hasLeadingBoundary = range.lowerBound == text.startIndex ||
                !isWordCharacter(text[text.index(before: range.lowerBound)])
            let hasTrailingBoundary = range.upperBound == text.endIndex ||
                !isWordCharacter(text[range.upperBound])
            if hasLeadingBoundary && hasTrailingBoundary { return true }
            guard range.upperBound < text.endIndex else { return false }
            searchStart = text.index(after: range.lowerBound)
        }
        return false
    }

    private static func isWordCharacter(_ character: Character) -> Bool {
        character.isLetter || character.isNumber
    }
}

enum TimeRangeFormatter {
    static func formatTime(_ date: Date, calendar: Calendar = .famical) -> String {
        time(date, calendar: calendar)
    }

    static func format(start: Date, end: Date, calendar: Calendar = .famical) -> String {
        let startText = time(start, calendar: calendar)
        guard start != end else { return startText }
        return "\(startText)–\(time(end, calendar: calendar))"
    }

    static func format(_ item: FamicalItem, on day: Date, calendar: Calendar = .famical) -> String? {
        guard let progress = item.multiDayProgress(on: day, calendar: calendar) else {
            return format(start: item.start, end: item.end, calendar: calendar)
        }
        if item.allDay {
            return "Tag \(progress.dayIndex)/\(progress.totalDays) · Ganztägig"
        }
        if progress.dayIndex == 1 {
            return "Tag \(progress.dayIndex)/\(progress.totalDays) · ab \(time(item.start, calendar: calendar))"
        }
        let effectiveEnd = item.end > item.start ? item.end.addingTimeInterval(-1) : item.start
        let lastDay = calendar.startOfDay(for: effectiveEnd)
        if calendar.isDate(day, inSameDayAs: lastDay) {
            return "Tag \(progress.dayIndex)/\(progress.totalDays) · bis \(time(item.end, calendar: calendar))"
        }
        return "Tag \(progress.dayIndex)/\(progress.totalDays) · Ganztägig"
    }

    private static func time(_ date: Date, calendar: Calendar) -> String {
        let components = calendar.dateComponents([.hour, .minute], from: date)
        let hour = components.hour ?? 0
        let minute = components.minute ?? 0
        return minute == 0 ? "\(hour)" : String(format: "%d:%02d", hour, minute)
    }
}

enum NowDivider {
    static func insertionIndex(in events: [FamicalItem], at now: Date) -> Int {
        events.filter { $0.isBeforeNowDivider(at: now) }.count
    }
}

enum ReminderTimeline {
    static func isVisible(_ item: FamicalItem, on day: Date, today: Date, calendar: Calendar = .famical) -> Bool {
        guard item.isReminder else { return false }
        let todayStart = calendar.startOfDay(for: today)
        if calendar.isDate(day, inSameDayAs: today), item.start < todayStart {
            return true
        }
        return calendar.isDate(item.start, inSameDayAs: day)
    }

    static func isPinned(_ item: FamicalItem, on day: Date, today: Date, calendar: Calendar = .famical) -> Bool {
        let isDueOnDay = calendar.isDate(item.start, inSameDayAs: day)
        let isOverdueToday = calendar.isDate(day, inSameDayAs: today) &&
            item.start < calendar.startOfDay(for: today)
        return item.isReminder &&
        (item.allDay && isDueOnDay || isOverdueToday)
    }

    static func isTimed(_ item: FamicalItem, on day: Date, calendar: Calendar = .famical) -> Bool {
        item.isReminder && !item.allDay && calendar.isDate(item.start, inSameDayAs: day)
    }
}

enum PersonAssignmentResolver {
    static func sourceDefaultIDs(sourceID: String, sourceTitle: String,
                                 members: [FamilyMember], sourceAssignments: [String: [String]]) -> [String] {
        sourceAssignments[sourceID] ?? PersonMatcher.matchedIDs(text: sourceTitle, members: members)
    }

    static func memberIDs(title: String, notes: String, sourceID: String, sourceTitle: String,
                          members: [FamilyMember], sourceAssignments: [String: [String]],
                          automaticMatching: Bool, assigneeNames: [String] = [],
                          isAssignedToCurrentUser: Bool = false, hashtags: [String] = [],
                          resolvedSourceDefaults: [String]? = nil) -> [String] {
        let sourceDefaults = resolvedSourceDefaults ??
            sourceDefaultIDs(sourceID: sourceID, sourceTitle: sourceTitle,
                             members: members, sourceAssignments: sourceAssignments)
        var assigneeMatches = PersonMatcher.matchedIDs(text: assigneeNames.joined(separator: " "),
                                                       members: members)
        if assigneeMatches.isEmpty && isAssignedToCurrentUser {
            assigneeMatches = PersonMatcher.matchedIDs(text: "mir ich me", members: members)
        }
        let contentMatches = automaticMatching
            ? PersonMatcher.matchedIDs(text: "\(title) \(notes) \(hashtags.joined(separator: " "))",
                                       members: members)
            : []
        let allMatches = assigneeMatches + contentMatches + sourceDefaults
        if allMatches.contains(where: { $0 != "all" }) {
            let matched = Set(allMatches.filter { $0 != "all" })
            return members.map(\.id).filter { matched.contains($0) && $0 != "all" }
        }
        if allMatches.contains("all") { return ["all"] }
        return members.contains(where: { $0.id == "all" }) ? ["all"] : []
    }
}

enum WeatherConditionKind: Equatable {
    case sun
    case cloud
    case rain
    case snow
    case storm
}

struct WeatherCondition: Equatable {
    let symbol: String
    let kind: WeatherConditionKind
}

enum WeatherCode {
    static func condition(for code: Int) -> WeatherCondition {
        switch code {
        case 0:
            return WeatherCondition(symbol: "sun.max.fill", kind: .sun)
        case 1, 2:
            return WeatherCondition(symbol: "cloud.sun.fill", kind: .sun)
        case 3:
            return WeatherCondition(symbol: "cloud.fill", kind: .cloud)
        case 45, 48:
            return WeatherCondition(symbol: "cloud.fog.fill", kind: .cloud)
        case 51...67, 80...82:
            return WeatherCondition(symbol: "cloud.rain.fill", kind: .rain)
        case 71...77, 85...86:
            return WeatherCondition(symbol: "snowflake", kind: .snow)
        case 95, 96, 99:
            return WeatherCondition(symbol: "cloud.bolt.rain.fill", kind: .storm)
        default:
            return WeatherCondition(symbol: "cloud.fill", kind: .cloud)
        }
    }
}

struct TimelineBounds: Equatable {
    let startHour: Int
    let endHour: Int

    static func calculate(items: [FamicalItem], defaultStart: Int = 7, defaultEnd: Int = 20, calendar: Calendar = .famical) -> TimelineBounds {
        let timed = items.filter { !$0.allDay }
        guard !timed.isEmpty else {
            return TimelineBounds(startHour: defaultStart, endHour: defaultEnd)
        }
        let earliest = timed.map { calendar.component(.hour, from: $0.start) }.min() ?? defaultStart
        let latest = timed.map { item -> Int in
            if item.isReminder {
                return calendar.component(.hour, from: item.start) + 1
            }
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
