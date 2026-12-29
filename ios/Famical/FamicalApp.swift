import SwiftUI
import UIKit

@main
struct FamicalApp: App {
    @StateObject private var preferences = PreferencesStore()
    @StateObject private var eventKit = EventKitService()
    @StateObject private var updates = UpdateService()
    @StateObject private var model = CalendarViewModel()
    @StateObject private var weather = WeatherService()
    @StateObject private var wolfmon = WolfmonService()

    var body: some Scene {
        WindowGroup {
            CalendarHomeView()
                .environmentObject(preferences)
                .environmentObject(eventKit)
                .environmentObject(updates)
                .environmentObject(model)
                .environmentObject(weather)
                .environmentObject(wolfmon)
                .environment(\.locale, Locale(identifier: "de_DE"))
                .environment(\.calendar, Calendar.famical)
                .environment(\.timeZone, Calendar.famical.timeZone)
                .preferredColorScheme(preferences.value.darkMode ? .dark : .light)
                .onAppear {
                    UIApplication.shared.isIdleTimerDisabled = preferences.value.keepScreenAwake
                }
                .onChange(of: preferences.value.keepScreenAwake) { UIApplication.shared.isIdleTimerDisabled = $0 }
        }
    }
}
