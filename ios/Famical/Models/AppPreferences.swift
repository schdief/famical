import Combine
import Foundation

struct AppPreferences: Codable {
    var members = FamilyMember.defaults
    var automaticPersonMatching = true
    var showSharedEventsInPeopleRows = false
    var defaultView = "Spalten"
    var dateRange = CalendarRange.sevenDays.rawValue
    var keepScreenAwake = true
    var refreshMinutes = 60
    var darkMode = false
    var demoMode = false
    var showUndatedReminders = false
    var showShoppingBudget = false
    var showWolfmonStatus = false
    var wolfmonURL = ""
    var disabledSourceIDs: Set<String> = []
    var sourceAssignments: [String: [String]] = [:]

    private enum CodingKeys: String, CodingKey {
        case members
        case automaticPersonMatching
        case showSharedEventsInPeopleRows
        case defaultView
        case dateRange
        case keepScreenAwake
        case refreshMinutes
        case darkMode
        case demoMode
        case showUndatedReminders
        case showShoppingBudget
        case showWolfmonStatus
        case wolfmonURL
        case disabledSourceIDs
        case sourceAssignments
    }

    init() {}

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        members = try container.decodeIfPresent([FamilyMember].self, forKey: .members) ?? FamilyMember.defaults
        automaticPersonMatching = try container.decodeIfPresent(Bool.self, forKey: .automaticPersonMatching) ?? true
        showSharedEventsInPeopleRows = try container.decodeIfPresent(Bool.self, forKey: .showSharedEventsInPeopleRows) ?? false
        defaultView = try container.decodeIfPresent(String.self, forKey: .defaultView) ?? "Spalten"
        dateRange = try container.decodeIfPresent(String.self, forKey: .dateRange) ?? CalendarRange.sevenDays.rawValue
        keepScreenAwake = try container.decodeIfPresent(Bool.self, forKey: .keepScreenAwake) ?? true
        refreshMinutes = try container.decodeIfPresent(Int.self, forKey: .refreshMinutes) ?? 60
        darkMode = try container.decodeIfPresent(Bool.self, forKey: .darkMode) ?? false
        demoMode = try container.decodeIfPresent(Bool.self, forKey: .demoMode) ?? false
        showUndatedReminders = try container.decodeIfPresent(Bool.self, forKey: .showUndatedReminders) ?? false
        showShoppingBudget = try container.decodeIfPresent(Bool.self, forKey: .showShoppingBudget) ?? false
        showWolfmonStatus = try container.decodeIfPresent(Bool.self, forKey: .showWolfmonStatus) ?? false
        wolfmonURL = try container.decodeIfPresent(String.self, forKey: .wolfmonURL) ?? ""
        disabledSourceIDs = try container.decodeIfPresent(Set<String>.self, forKey: .disabledSourceIDs) ?? []
        sourceAssignments = try container.decodeIfPresent([String: [String]].self, forKey: .sourceAssignments) ?? [:]
    }
}

final class PreferencesStore: ObservableObject {
    @Published var value: AppPreferences {
        didSet { save() }
    }

    private let key = "famical.preferences.v1"

    init() {
        if let data = UserDefaults.standard.data(forKey: key),
           let decoded = try? JSONDecoder().decode(AppPreferences.self, from: data) {
            value = decoded
        } else {
            value = AppPreferences()
        }
    }

    private func save() {
        guard let data = try? JSONEncoder().encode(value) else { return }
        UserDefaults.standard.set(data, forKey: key)
    }
}
