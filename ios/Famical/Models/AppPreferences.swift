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
    var disabledSourceIDs: Set<String> = []
    var sourceAssignments: [String: [String]] = [:]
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
