import Combine
import Foundation

enum CalendarDisplay: String, CaseIterable, Identifiable, Equatable {
    case columns = "Spalten"
    case people = "Personen"
    case timeline = "Zeitleiste"
    var id: String { rawValue }
}

final class CalendarViewModel: ObservableObject {
    @Published var selectedDate = Date()
    @Published var now = Date()
    @Published var selectedRange: CalendarRange = .sevenDays
    @Published var selectedDisplay: CalendarDisplay = .columns
    @Published var personFilter = PersonFilterSelection.all
    @Published var itemTypeFilter: ItemTypeFilter = .both
    @Published var lastRefreshDate: Date?
    private var lastDateNavigation = Date()
    private var lastObservedDay = Calendar.famical.startOfDay(for: Date())

    func togglePersonFilter(_ id: String, members: [FamilyMember]) {
        personFilter.toggleMember(id, availableMemberIDs: Set(members.map(\.id)))
    }

    func prunePersonFilter(members: [FamilyMember]) {
        personFilter = personFilter.pruned(to: Set(members.map(\.id)))
    }

    func matches(item: FamicalItem) -> Bool {
        personFilter.matches(memberIDs: item.memberIDs) &&
        itemTypeFilter.matches(isReminder: item.isReminder)
    }

    var visibleDays: [Date] { selectedRange.dates(around: selectedDate) }

    var monthTitle: String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "de_DE")
        formatter.timeZone = Calendar.famical.timeZone
        formatter.dateFormat = "LLLL yyyy"
        return formatter.string(from: selectedDate).capitalized
    }

    func moveDate(by direction: Int) {
        let amount = selectedRange == .threeDays ? 3 : 7
        selectedDate = Calendar.famical.date(byAdding: .day, value: direction * amount, to: selectedDate) ?? selectedDate
        lastDateNavigation = Date()
    }

    func jumpToToday() {
        selectedDate = Date()
        lastDateNavigation = Date()
    }

    func tick() {
        now = Date()
        let currentDay = Calendar.famical.startOfDay(for: now)
        if !Calendar.famical.isDate(lastObservedDay, inSameDayAs: currentDay),
           Calendar.famical.isDate(selectedDate, inSameDayAs: lastObservedDay) {
            selectedDate = now
            lastDateNavigation = now
        } else if !Calendar.famical.isDate(selectedDate, inSameDayAs: now),
                  now.timeIntervalSince(lastDateNavigation) >= 15 * 60 {
            selectedDate = now
            lastDateNavigation = now
        }
        lastObservedDay = currentDay
    }

    func refresh(eventKit: EventKitService, preferences: AppPreferences, updates: UpdateService) {
        now = Date()
        guard !preferences.demoMode else {
            lastRefreshDate = now
            Task { await updates.check() }
            return
        }
        guard let interval = selectedRange.window(around: selectedDate) else { return }
        if eventKit.hasAnyReadAccess {
            eventKit.refresh(window: interval, preferences: preferences)
        }
        lastRefreshDate = now
        Task { await updates.check() }
    }

    func demoItems() -> [FamicalItem] {
        let today = Calendar.famical.startOfDay(for: now)
        func at(_ hour: Int, _ minute: Int = 0, day: Int = 0) -> Date {
            let date = Calendar.famical.date(byAdding: .day, value: day, to: today) ?? today
            return Calendar.famical.date(bySettingHour: hour, minute: minute, second: 0, of: date) ?? date
        }
        return [
            FamicalItem(id: "demo-1", title: "Frühstück & Wochenplan", notes: "Gemeinsam in den Tag starten", start: at(8, 0), end: at(8, 45), allDay: false, memberIDs: ["all"], isReminder: false),
            FamicalItem(id: "demo-2", title: "Schwimmkurs", notes: "Hallenbad", start: at(15, 30), end: at(16, 30), allDay: false, memberIDs: ["adrian", "keno"], isReminder: false),
            FamicalItem(id: "demo-3", title: "Kinderarzt", notes: "U-Heft mitnehmen", start: at(17, 0), end: at(17, 30), allDay: false, memberIDs: ["sienna", "mama"], isReminder: false),
            FamicalItem(id: "demo-4", title: "Brot und Milch kaufen", notes: "", start: at(12), end: at(12), allDay: true, memberIDs: ["papa"], isReminder: true),
            FamicalItem(id: "demo-5", title: "Ausflug planen", notes: "", start: at(10), end: at(10), allDay: true, memberIDs: ["all"], isReminder: true),
            FamicalItem(id: "demo-6", title: "Musikschule", notes: "", start: at(16), end: at(17), allDay: false, memberIDs: ["keno"], isReminder: false, calendarTitle: "Familie")
        ]
    }

    func visibleItems(eventKit: EventKitService, preferences: AppPreferences) -> [FamicalItem] {
        if preferences.demoMode || !eventKit.hasAnyReadAccess {
            return demoItems()
        }
        return eventKit.items
    }

    func formatWeekday(_ date: Date, abbreviated: Bool = false) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "de_DE")
        formatter.timeZone = Calendar.famical.timeZone
        formatter.dateFormat = abbreviated ? "EE" : "EEEE"
        return formatter.string(from: date).capitalized
    }

    func formatShortDay(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "de_DE")
        formatter.timeZone = Calendar.famical.timeZone
        formatter.dateFormat = "EE d."
        return formatter.string(from: date)
    }

    func formatTime(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "de_DE")
        formatter.timeZone = Calendar.famical.timeZone
        formatter.dateFormat = "HH:mm"
        return formatter.string(from: date)
    }
}
