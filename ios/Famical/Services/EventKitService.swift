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
    enum PermissionState: Equatable {
        case notDetermined
        case authorized
        case fullAccess
        case writeOnly
        case denied
        case restricted

        var canRead: Bool {
            self == .authorized || self == .fullAccess
        }

        var description: String {
            switch self {
            case .notDetermined: return "Noch nicht freigegeben"
            case .authorized, .fullAccess: return "Voller Zugriff"
            case .writeOnly: return "Nur Schreibzugriff"
            case .denied: return "Zugriff abgelehnt"
            case .restricted: return "Durch iOS eingeschränkt"
            }
        }
    }

    @Published private(set) var calendarAccess: PermissionState = .notDetermined
    @Published private(set) var remindersAccess: PermissionState = .notDetermined
    @Published private(set) var sources: [CalendarSource] = []
    @Published private(set) var items: [FamicalItem] = []
    @Published private(set) var errorMessage: String?

    var hasCalendarAccess: Bool { calendarAccess.canRead }
    var hasRemindersAccess: Bool { remindersAccess.canRead }
    var hasAnyReadAccess: Bool { hasCalendarAccess || hasRemindersAccess }
    var hasFullAccess: Bool { hasCalendarAccess && hasRemindersAccess }
    var hasIncompleteAccess: Bool { !hasFullAccess }

    var missingPermissionNames: String {
        var names: [String] = []
        if !hasCalendarAccess { names.append("Kalender") }
        if !hasRemindersAccess { names.append("Erinnerungen") }
        return names.joined(separator: " und ")
    }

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
        calendarAccess = permissionState(for: .event)
        remindersAccess = permissionState(for: .reminder)
        if hasFullAccess { errorMessage = nil }
        if hasAnyReadAccess {
            loadSources()
        } else {
            sources = []
            items = []
        }
    }

    func requestAccess(completion: @escaping (_ shouldOpenSettings: Bool) -> Void) {
        requestEventAccessIfNeeded { [weak self] eventError in
            guard let self else { return }
            self.requestReminderAccessIfNeeded { reminderError in
                DispatchQueue.main.async {
                    self.refreshAuthorizationState()
                    if let error = eventError ?? reminderError {
                        self.errorMessage = "Der Zugriff konnte nicht vollständig angefragt werden (\(error.localizedDescription)). Bitte aktiviere Kalender und Erinnerungen in den iOS-Einstellungen."
                    } else if !self.hasFullAccess {
                        self.errorMessage = "Für den fehlenden Lesezugriff auf \(self.missingPermissionNames) bitte Famical in den iOS-Einstellungen freigeben."
                    } else {
                        self.errorMessage = nil
                    }
                    completion(self.hasIncompleteAccess)
                }
            }
        }
    }

    func loadSources() {
        guard hasAnyReadAccess else {
            sources = []
            return
        }
        let eventSources = hasCalendarAccess ? store.calendars(for: .event).map {
            CalendarSource(id: $0.calendarIdentifier, title: $0.title, kind: .event, calendar: $0)
        } : []
        let reminderSources = hasRemindersAccess ? store.calendars(for: .reminder).map {
            CalendarSource(id: $0.calendarIdentifier, title: $0.title, kind: .reminder, calendar: $0)
        } : []
        sources = eventSources + reminderSources
    }

    func refresh(window: DateInterval, preferences: AppPreferences) {
        guard hasAnyReadAccess else {
            items = []
            return
        }
        loadSources()
        let enabledSources = sources.filter { !preferences.disabledSourceIDs.contains($0.id) }
        let eventCalendars = hasCalendarAccess ? enabledSources.filter { $0.kind == .event }.map(\.calendar) : []
        let reminderCalendars = hasRemindersAccess ? enabledSources.filter { $0.kind == .reminder }.map(\.calendar) : []
        let eventPredicate = store.predicateForEvents(withStart: window.start,
                                                       end: window.end,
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
        let metadataBridge = FamicalReminderMetadataBridge()
        let allIncompletePredicate = store.predicateForIncompleteReminders(withDueDateStarting: nil, ending: nil, calendars: reminderCalendars)
        store.fetchReminders(matching: allIncompletePredicate) { [weak self] dueReminders in
            guard let self, self.reminderFetchID == fetchID else { return }
            let reminders = Self.unique((dueReminders ?? []).filter { reminder in
                ReminderDueDate.shouldInclude(reminder.dueDateComponents,
                                              before: window.end,
                                              showUndatedReminders: preferences.showUndatedReminders)
            })
            let mapped = reminders.map { reminder -> FamicalItem in
                let metadata = metadataBridge.metadata(for: reminder)
                let date = ReminderDueDate.resolve(reminder.dueDateComponents)
                    ?? Calendar.famical.startOfDay(for: Date())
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
                                     preferences: preferences,
                                     assigneeNames: metadata.assigneeNames,
                                     isAssignedToCurrentUser: metadata.isAssignedToCurrentUser,
                                     hashtags: metadata.hashtags)
            }
            DispatchQueue.main.async {
                guard self.reminderFetchID == fetchID else { return }
                self.items = events + mapped
                if self.hasFullAccess { self.errorMessage = nil }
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
                          completed: Bool, preferences: AppPreferences, assigneeNames: [String] = [],
                          isAssignedToCurrentUser: Bool = false, hashtags: [String] = []) -> FamicalItem {
        let members = PersonAssignmentResolver.memberIDs(title: title,
                                                         notes: notes,
                                                         sourceID: sourceID,
                                                         sourceTitle: sourceTitle,
                                                         members: preferences.members,
                                                         sourceAssignments: preferences.sourceAssignments,
                                                         automaticMatching: preferences.automaticPersonMatching,
                                                         assigneeNames: assigneeNames,
                                                         isAssignedToCurrentUser: isAssignedToCurrentUser,
                                                         hashtags: hashtags)
        return FamicalItem(id: id, title: title, notes: notes, start: start, end: end,
                           allDay: allDay, memberIDs: members, isReminder: reminder,
                           isCompleted: completed, calendarTitle: sourceTitle)
    }

    private func permissionState(for entityType: EKEntityType) -> PermissionState {
        let status = EKEventStore.authorizationStatus(for: entityType)
        if #available(iOS 17.0, *) {
            switch status {
            case .notDetermined: return .notDetermined
            case .restricted: return .restricted
            case .denied: return .denied
            case .authorized: return .authorized
            case .fullAccess: return .fullAccess
            case .writeOnly: return .writeOnly
            @unknown default: return .restricted
            }
        }
        switch status {
        case .notDetermined: return .notDetermined
        case .restricted: return .restricted
        case .denied: return .denied
        case .authorized: return .authorized
        @unknown default: return .restricted
        }
    }

    private func requestEventAccessIfNeeded(completion: @escaping (Error?) -> Void) {
        guard EKEventStore.authorizationStatus(for: .event) == .notDetermined else {
            completion(nil)
            return
        }
        if #available(iOS 17.0, *) {
            store.requestFullAccessToEvents { granted, error in
                completion(error ?? (granted ? nil : Self.permissionError))
            }
        } else {
            store.requestAccess(to: .event) { granted, error in
                completion(error ?? (granted ? nil : Self.permissionError))
            }
        }
    }

    private func requestReminderAccessIfNeeded(completion: @escaping (Error?) -> Void) {
        guard EKEventStore.authorizationStatus(for: .reminder) == .notDetermined else {
            completion(nil)
            return
        }
        if #available(iOS 17.0, *) {
            store.requestFullAccessToReminders { granted, error in
                completion(error ?? (granted ? nil : Self.permissionError))
            }
        } else {
            store.requestAccess(to: .reminder) { granted, error in
                completion(error ?? (granted ? nil : Self.permissionError))
            }
        }
    }

    private static func unique(_ reminders: [EKReminder]) -> [EKReminder] {
        var identifiers = Set<String>()
        return reminders.filter { identifiers.insert($0.calendarItemIdentifier).inserted }
    }

    private static let permissionError = NSError(
        domain: "Famical.EventKit",
        code: 1,
        userInfo: [NSLocalizedDescriptionKey: "Die Berechtigung wurde nicht erteilt"]
    )
}

extension Notification.Name {
    static let famicalEventStoreDidChange = Notification.Name("FamicalEventStoreDidChange")
}
