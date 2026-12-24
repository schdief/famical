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
    @Published private(set) var shoppingBudget = ShoppingBudget.missing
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
    private let eventQueue = DispatchQueue(label: "io.github.schdief.famical.eventkit", qos: .userInitiated)
    private var refreshToken = UUID()

    init() {
        calendarAccess = permissionState(for: .event)
        remindersAccess = permissionState(for: .reminder)
        NotificationCenter.default.addObserver(self, selector: #selector(eventStoreChanged), name: .EKEventStoreChanged, object: store)
    }

    deinit {
        NotificationCenter.default.removeObserver(self)
    }

    func refreshAuthorizationState() {
        calendarAccess = permissionState(for: .event)
        remindersAccess = permissionState(for: .reminder)
        if hasFullAccess { errorMessage = nil }
        if !hasRemindersAccess { shoppingBudget = .missing }
        if !hasAnyReadAccess {
            refreshToken = UUID()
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
        let token = UUID()
        refreshToken = token
        let canReadEvents = hasCalendarAccess
        let canReadReminders = hasRemindersAccess
        guard hasAnyReadAccess else {
            sources = []
            return
        }
        eventQueue.async { [weak self] in
            guard let self else { return }
            let fetchedSources = self.fetchSources(canReadEvents: canReadEvents, canReadReminders: canReadReminders)
            DispatchQueue.main.async {
                guard self.refreshToken == token else { return }
                self.sources = fetchedSources
            }
        }
    }

    func refresh(window: DateInterval, preferences: AppPreferences) {
        guard hasAnyReadAccess else {
            refreshToken = UUID()
            items = []
            shoppingBudget = .missing
            return
        }
        let token = UUID()
        refreshToken = token
        let canReadEvents = hasCalendarAccess
        let canReadReminders = hasRemindersAccess
        eventQueue.async { [weak self] in
            guard let self else { return }
            let fetchedSources = self.fetchSources(canReadEvents: canReadEvents,
                                                   canReadReminders: canReadReminders)
            let enabledSources = fetchedSources.filter { !preferences.disabledSourceIDs.contains($0.id) }
            let eventCalendars = canReadEvents ? enabledSources.filter { $0.kind == .event }.map(\.calendar) : []
            let reminderCalendars = canReadReminders ? enabledSources.filter { $0.kind == .reminder }.map(\.calendar) : []
            let sourceDefaults = self.sourceDefaults(for: fetchedSources, preferences: preferences)
            let eventPredicate = self.store.predicateForEvents(withStart: window.start,
                                                                end: window.end,
                                                                calendars: eventCalendars)
            let events = eventCalendars.isEmpty ? [] :
                self.store.events(matching: eventPredicate).map { event in
                    self.makeItem(id: event.eventIdentifier ?? UUID().uuidString,
                                  title: event.title ?? "Ohne Titel",
                                  notes: event.notes ?? "",
                                  start: event.startDate,
                                  end: event.endDate,
                                  allDay: event.isAllDay,
                                  sourceID: event.calendar.calendarIdentifier,
                                  sourceTitle: event.calendar.title,
                                  reminder: false,
                                  completed: false,
                                  preferences: preferences,
                                  resolvedSourceDefaults: sourceDefaults[event.calendar.calendarIdentifier, default: []])
                }

            guard !reminderCalendars.isEmpty else {
                self.publish(items: events, sources: fetchedSources, shoppingBudget: .missing, token: token)
                return
            }

            let metadataBridge = FamicalReminderMetadataBridge()
            let predicate = self.store.predicateForIncompleteReminders(withDueDateStarting: nil,
                                                                         ending: nil,
                                                                         calendars: reminderCalendars)
            self.store.fetchReminders(matching: predicate) { [weak self] dueReminders in
                guard let self else { return }
                self.eventQueue.async {
                    let selection = Self.selectReminders(dueReminders ?? [], before: window.end, preferences: preferences)
                    let mapped = selection.items.map { reminder -> FamicalItem in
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
                                             hashtags: metadata.hashtags,
                                             resolvedSourceDefaults: sourceDefaults[reminder.calendar.calendarIdentifier, default: []])
                    }
                    self.publish(items: events + mapped, sources: fetchedSources, shoppingBudget: selection.budget, token: token)
                }
            }
        }
    }

    func setReminder(_ item: FamicalItem, completed: Bool) {
        eventQueue.async { [weak self] in
            guard let self else { return }
            guard let reminder = self.store.calendarItem(withIdentifier: item.id) as? EKReminder else {
                DispatchQueue.main.async { self.errorMessage = "Erinnerung nicht mehr verfügbar. Bitte aktualisieren." }
                return
            }
            reminder.isCompleted = completed
            reminder.completionDate = completed ? Date() : nil
            do {
                try self.store.save(reminder, commit: true)
            } catch {
                DispatchQueue.main.async {
                    self.errorMessage = "Erinnerung konnte nicht gespeichert werden: \(error.localizedDescription)"
                }
            }
        }
    }

    @objc private func eventStoreChanged() {
        NotificationCenter.default.post(name: .famicalEventStoreDidChange, object: nil)
    }

    private func makeItem(id: String, title: String, notes: String, start: Date, end: Date,
                          allDay: Bool, sourceID: String, sourceTitle: String, reminder: Bool,
                          completed: Bool, preferences: AppPreferences, assigneeNames: [String] = [],
                          isAssignedToCurrentUser: Bool = false, hashtags: [String] = [],
                          resolvedSourceDefaults: [String]? = nil) -> FamicalItem {
        let members = PersonAssignmentResolver.memberIDs(title: title,
                                                         notes: notes,
                                                         sourceID: sourceID,
                                                         sourceTitle: sourceTitle,
                                                         members: preferences.members,
                                                         sourceAssignments: preferences.sourceAssignments,
                                                         automaticMatching: preferences.automaticPersonMatching,
                                                         assigneeNames: assigneeNames,
                                                         isAssignedToCurrentUser: isAssignedToCurrentUser,
                                                         hashtags: hashtags,
                                                         resolvedSourceDefaults: resolvedSourceDefaults)
        return FamicalItem(id: id, title: title, notes: notes, start: start, end: end,
                           allDay: allDay, memberIDs: members, isReminder: reminder,
                           isCompleted: completed, calendarTitle: sourceTitle)
    }

    private func fetchSources(canReadEvents: Bool, canReadReminders: Bool) -> [CalendarSource] {
        let eventSources = canReadEvents ? store.calendars(for: .event).map {
            CalendarSource(id: $0.calendarIdentifier, title: $0.title, kind: .event, calendar: $0)
        } : []
        let reminderSources = canReadReminders ? store.calendars(for: .reminder).map {
            CalendarSource(id: $0.calendarIdentifier, title: $0.title, kind: .reminder, calendar: $0)
        } : []
        return eventSources + reminderSources
    }

    private func sourceDefaults(for sources: [CalendarSource],
                                preferences: AppPreferences) -> [String: [String]] {
        Dictionary(sources.map { source in
            (source.id, PersonAssignmentResolver.sourceDefaultIDs(sourceID: source.id,
                                                                  sourceTitle: source.title,
                                                                  members: preferences.members,
                                                                  sourceAssignments: preferences.sourceAssignments))
        }, uniquingKeysWith: { first, _ in first })
    }

    private func publish(items: [FamicalItem], sources: [CalendarSource], shoppingBudget: ShoppingBudget, token: UUID) {
        DispatchQueue.main.async { [weak self] in
            guard let self, self.refreshToken == token else { return }
            self.sources = sources
            self.items = items
            self.shoppingBudget = self.hasRemindersAccess ? shoppingBudget : .missing
            if self.hasFullAccess { self.errorMessage = nil }
        }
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

    static func selectReminders(_ reminders: [EKReminder], before windowEnd: Date,
                                preferences: AppPreferences) -> (items: [EKReminder], budget: ShoppingBudget) {
        var identifiers = Set<String>()
        var items: [EKReminder] = []
        var budget = ShoppingBudget.missing
        for reminder in reminders where !reminder.isCompleted {
            guard identifiers.insert(reminder.calendarItemIdentifier).inserted else { continue }
            if preferences.showShoppingBudget,
               reminder.title?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() == "shopping" {
                budget = budget == .missing
                    ? ShoppingBudget(notes: reminder.notes ?? "", updatedAt: reminder.lastModifiedDate ?? reminder.creationDate)
                    : .multiple
            } else if ReminderDueDate.shouldInclude(reminder.dueDateComponents, before: windowEnd,
                                                     showUndatedReminders: preferences.showUndatedReminders) {
                items.append(reminder)
            }
        }
        return (items, budget)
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
