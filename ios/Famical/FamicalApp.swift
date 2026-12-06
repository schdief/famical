import SwiftUI
import UIKit

@main
struct FamicalApp: App {
    @StateObject private var preferences = PreferencesStore()
    @StateObject private var eventKit = EventKitService()
    @StateObject private var updates = UpdateService()
    @StateObject private var model = CalendarViewModel()
    @StateObject private var weather = WeatherService()

    var body: some Scene {
        WindowGroup {
            CalendarHomeView()
                .environmentObject(preferences)
                .environmentObject(eventKit)
                .environmentObject(updates)
                .environmentObject(model)
                .environmentObject(weather)
                .environment(\.locale, Locale(identifier: "de_DE"))
                .environment(\.calendar, Calendar.famical)
                .environment(\.timeZone, Calendar.famical.timeZone)
                .preferredColorScheme(preferences.value.darkMode ? .dark : .light)
                .onAppear {
                    UIApplication.shared.isIdleTimerDisabled = preferences.value.keepScreenAwake
                    eventKit.refreshAuthorizationState()
                    model.refresh(eventKit: eventKit, preferences: preferences.value, updates: updates)
                }
                .onChange(of: preferences.value.keepScreenAwake) { UIApplication.shared.isIdleTimerDisabled = $0 }
        }
    }
}
