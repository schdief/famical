import Combine
import EventKit
import Foundation

struct CalendarSource: Identifiable {
    enum Kind: Equatable { case event, reminder }
    let id: String
    let title: String
    let kind: Kind
    let calendar: EKCalendar
}

final class EventKitService: ObservableObject {
    enum AccessState { case notDetermined, authorized, denied }

    @Published private(set) var accessState: AccessState = .notDetermined
    @Published private(set) var sources: [CalendarSource] = []
    @Published private(set) var items: [FamicalItem] = []
    @Published private(set) var errorMessage: String?

    private let store = EKEventStore()
    private var reminderFetchID = UUID()

    init() {
        refreshAuthorizationState()
        NotificationCenter.default.addObserver(self, selector: #selector(eventStoreChanged), name: .EKEventStoreChanged, object: store)
    }

    deinit {
        NotificationCenter.default.removeObserver(self)
    }

    func refreshAuthorizationState() {
        let events = EKEventStore.authorizationStatus(for: .event)
        let reminders = EKEventStore.authorizationStatus(for: .reminder)
        if isAuthorized(events) && isAuthorized(reminders) {
            accessState = .authorized
        } else if events == .denied || events == .restricted || reminders == .denied || reminders == .restricted {
            accessState = .denied
        } else {
            accessState = .notDetermined
        }
        if accessState == .authorized { loadSources() }
    }

    func requestAccess(completion: @escaping () -> Void) {
        let requestReminders: (Bool) -> Void = { [weak self] previousFailure in
            guard let self else { return }
            let finish: (Bool) -> Void = { failed in
                DispatchQueue.main.async {
                    self.refreshAuthorizationState()
                    self.errorMessage = failed ? "Der Zugriff auf Kalender oder Erinnerungen wurde nicht vollständig erlaubt." : nil
                    completion()
                }
            }
            guard EKEventStore.authorizationStatus(for: .reminder) == .notDetermined else {
                finish(previousFailure)
                return
            }
            if #available(iOS 17.0, *) {
                self.store.requestFullAccessToReminders { granted, error in
                    finish(previousFailure || !granted || error != nil)
                }
            } else {
                self.store.requestAccess(to: .reminder) { granted, error in
                    finish(previousFailure || !granted || error != nil)
                }
            }
        }
        guard EKEventStore.authorizationStatus(for: .event) == .notDetermined else {
            requestReminders(false)
            return
        }
        if #available(iOS 17.0, *) {
            store.requestFullAccessToEvents { granted, error in
                requestReminders(!granted || error != nil)
            }
        } else {
            store.requestAccess(to: .event) { granted, error in
                requestReminders(!granted || error != nil)
            }
        }
    }

    func loadSources() {
        guard accessState == .authorized else { return }
        let eventSources = store.calendars(for: .event).map {
            CalendarSource(id: $0.calendarIdentifier, title: $0.title, kind: .event, calendar: $0)
        }
        let reminderSources = store.calendars(for: .reminder).map {
            CalendarSource(id: $0.calendarIdentifier, title: $0.title, kind: .reminder, calendar: $0)
        }
        sources = eventSources + reminderSources
    }

    func refresh(window: DateInterval, preferences: AppPreferences) {
        guard accessState == .authorized else { return }
        loadSources()
        let enabledSources = sources.filter { !preferences.disabledSourceIDs.contains($0.id) }
        let eventCalendars = enabledSources.filter { $0.kind == .event }.map(\.calendar)
        let reminderCalendars = enabledSources.filter { $0.kind == .reminder }.map(\.calendar)
        let eventPredicate = store.predicateForEvents(withStart: window.start.addingTimeInterval(-2 * 86400),
                                                       end: window.end.addingTimeInterval(2 * 86400),
                                                       calendars: eventCalendars)
        let events: [FamicalItem] = eventCalendars.isEmpty ? [] : store.events(matching: eventPredicate).map { event in
            makeItem(id: event.eventIdentifier ?? UUID().uuidString,
                     title: event.title ?? "Ohne Titel",
                     notes: event.notes ?? "",
                     start: event.startDate,
                     end: event.endDate,
                     allDay: event.isAllDay,
                     sourceID: event.calendar.calendarIdentifier,
                     sourceTitle: event.calendar.title,
                     reminder: false,
                     completed: false,
                     preferences: preferences)
        }
        guard !reminderCalendars.isEmpty else {
            items = events
            return
        }
        let fetchID = UUID()
        reminderFetchID = fetchID
        let allIncompletePredicate = store.predicateForIncompleteReminders(withDueDateStarting: nil, ending: nil, calendars: reminderCalendars)
        store.fetchReminders(matching: allIncompletePredicate) { [weak self] dueReminders in
            guard let self, self.reminderFetchID == fetchID else { return }
            let reminders = Self.unique((dueReminders ?? []).filter { reminder in
                guard let components = reminder.dueDateComponents,
                      let dueDate = Calendar.famical.date(from: components) else { return true }
                return dueDate < window.end
            })
            let mapped = reminders.map { reminder -> FamicalItem in
                let date = reminder.dueDateComponents.flatMap { Calendar.famical.date(from: $0) } ?? window.start
                return self.makeItem(id: reminder.calendarItemIdentifier,
                                     title: reminder.title ?? "Erinnerung",
                                     notes: reminder.notes ?? "",
                                     start: date,
                                     end: date,
                                     allDay: reminder.dueDateComponents?.hour == nil,
                                     sourceID: reminder.calendar.calendarIdentifier,
                                     sourceTitle: reminder.calendar.title,
                                     reminder: true,
                                     completed: reminder.isCompleted,
                                     preferences: preferences)
            }
            DispatchQueue.main.async {
                guard self.reminderFetchID == fetchID else { return }
                self.items = events + mapped
                self.errorMessage = nil
            }
        }
    }

    func setReminder(_ item: FamicalItem, completed: Bool) {
        guard let reminder = store.calendarItem(withIdentifier: item.id) as? EKReminder else {
            errorMessage = "Erinnerung nicht mehr verfügbar. Bitte aktualisieren."
            return
        }
        reminder.isCompleted = completed
        if completed { reminder.completionDate = Date() } else { reminder.completionDate = nil }
        do {
            try store.save(reminder, commit: true)
        } catch {
            errorMessage = "Erinnerung konnte nicht gespeichert werden: \(error.localizedDescription)"
        }
    }

    @objc private func eventStoreChanged() {
        NotificationCenter.default.post(name: .famicalEventStoreDidChange, object: nil)
    }

    private func makeItem(id: String, title: String, notes: String, start: Date, end: Date,
                          allDay: Bool, sourceID: String, sourceTitle: String, reminder: Bool,
                          completed: Bool, preferences: AppPreferences) -> FamicalItem {
        let defaults = preferences.sourceAssignments[sourceID] ?? ["all"]
        let members = preferences.automaticPersonMatching
            ? PersonMatcher.match(text: "\(title) \(notes)", members: preferences.members, defaults: defaults)
            : defaults
        return FamicalItem(id: id, title: title, notes: notes, start: start, end: end,
                           allDay: allDay, memberIDs: members, isReminder: reminder,
                           isCompleted: completed, calendarTitle: sourceTitle)
    }

    private func isAuthorized(_ status: EKAuthorizationStatus) -> Bool {
        if #available(iOS 17.0, *) { return status == .fullAccess }
        return status == .authorized
    }

    private static func unique(_ reminders: [EKReminder]) -> [EKReminder] {
        var identifiers = Set<String>()
        return reminders.filter { identifiers.insert($0.calendarItemIdentifier).inserted }
    }
}

extension Notification.Name {
    static let famicalEventStoreDidChange = Notification.Name("FamicalEventStoreDidChange")
}
