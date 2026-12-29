import SwiftUI
import UIKit
import CoreLocation

struct SettingsView: View {
    @EnvironmentObject private var preferences: PreferencesStore
    @EnvironmentObject private var eventKit: EventKitService
    @EnvironmentObject private var updates: UpdateService
    @EnvironmentObject private var model: CalendarViewModel
    @EnvironmentObject private var weather: WeatherService
    @EnvironmentObject private var wolfmon: WolfmonService
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationView {
            Form {
                viewSection
                calendarSection
                weatherSection
                wolfmonSection
                familySection
                displaySection
                updateSection
            }
            .navigationTitle("Einstellungen")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Fertig") { dismiss() }
                }
            }
            .onAppear { eventKit.refreshAuthorizationState() }
        }
        .navigationViewStyle(.stack)
    }

    private var weatherSection: some View {
        Section(header: Text("Wetter & Standort")) {
            Text(weather.statusDescription)
                .font(.footnote).foregroundColor(.secondary)
            if let error = weather.errorMessage {
                Text(error).font(.footnote).foregroundColor(.red)
            }
            Button {
                switch weather.authorizationStatus {
                case .authorizedAlways, .authorizedWhenInUse:
                    weather.refresh(force: true)
                case .denied, .restricted:
                    openAppSettings()
                default:
                    weather.requestPermission()
                }
            } label: {
                HStack {
                    Text(weather.authorizationStatus == .denied || weather.authorizationStatus == .restricted
                         ? "Einstellungen öffnen"
                         : weather.authorizationStatus == .authorizedAlways || weather.authorizationStatus == .authorizedWhenInUse
                            ? "Wetter aktualisieren"
                            : "Standort erlauben")
                    Spacer()
                    if weather.isLoading { ProgressView() }
                }
            }
            if let forecast = weather.forecast {
                Label("Heute: \(Int(forecast.maximumTemperature.rounded()))°", systemImage: forecast.condition.symbol)
            }
            Text("Famical übermittelt Koordinaten an Open-Meteo für die Wettervorhersage und speichert sie nicht selbst.")
                .font(.caption).foregroundColor(.secondary)
        }
    }

    private var wolfmonSection: some View {
        Section(header: Text("Wärmepumpe (Wolfmon)")) {
            Toggle("Wärmepumpenstatus anzeigen", isOn: binding(\.showWolfmonStatus))
            if preferences.value.showWolfmonStatus {
                TextField("http://192.168.x.x:8787", text: binding(\.wolfmonURL))
                    .keyboardType(.URL)
                    .textInputAutocapitalization(.never)
                    .disableAutocorrection(true)
                    .accessibilityLabel("Wolfmon-Adresse")
                    .onSubmit { testWolfmon() }
                Text("Adresse der Wolfmon-Oberfläche im Heimnetz, mit http:// oder https://. Die Statuskachel unten links öffnet sie.")
                    .font(.footnote).foregroundColor(.secondary)
                Button("Verbindung testen") { testWolfmon() }
                    .disabled(WolfmonService.normalizedURL(preferences.value.wolfmonURL) == nil)
                if wolfmon.dashboardURL != nil,
                   wolfmon.dashboardURL == WolfmonService.normalizedURL(preferences.value.wolfmonURL) {
                    Text("\(wolfmon.status.title): \(wolfmon.status.detail)")
                        .font(.footnote).foregroundColor(.secondary)
                }
            }
        }
    }

    private func testWolfmon() {
        let url = preferences.value.wolfmonURL
        Task { await wolfmon.refresh(urlString: url, force: true) }
    }

    private var viewSection: some View {
        Section(header: Text("Ansicht & Filter")) {
            Picker("Ansicht", selection: $model.selectedDisplay) {
                ForEach(CalendarDisplay.allCases) { Text($0.rawValue).tag($0) }
            }
            Picker("Zeitraum", selection: $model.selectedRange) {
                ForEach(CalendarRange.allCases) { Text($0.rawValue).tag($0) }
            }
            Picker("Termine & Erinnerungen", selection: $model.itemTypeFilter) {
                ForEach(ItemTypeFilter.allCases) { Text($0.rawValue).tag($0) }
            }
            HStack {
                Button("Alle") { model.personFilter.selectAll() }
                    .disabled(model.personFilter.isAll)
                Spacer()
                Button("Keine") { model.personFilter.selectNone() }
                    .disabled(!model.personFilter.isAll && model.personFilter.memberIDs.isEmpty)
            }
            ForEach(preferences.value.members.filter { $0.id != "all" }) { member in
                let selected = !model.personFilter.isAll && model.personFilter.memberIDs.contains(member.id)
                Button {
                    model.togglePersonFilter(member.id, members: preferences.value.members)
                } label: {
                    HStack {
                        Circle().fill(Color(hex: member.color)).frame(width: 11, height: 11)
                        Text(member.name).foregroundColor(.primary)
                        Spacer()
                        if selected { Image(systemName: "checkmark").foregroundColor(Color(hex: member.color)) }
                    }
                }
                .buttonStyle(.plain)
            }
            HStack {
                Button("‹ Zurück") { model.moveDate(by: -1) }
                    .lineLimit(1)
                Button("Heute") { model.jumpToToday() }
                    .lineLimit(1)
                Button("Weiter ›") { model.moveDate(by: 1) }
                    .lineLimit(1)
            }
            HStack {
                Text(model.monthTitle).font(.subheadline.weight(.semibold))
                Spacer()
                Text(model.selectedRange.rawValue).font(.caption).foregroundColor(.secondary)
            }
            Button {
                model.refresh(eventKit: eventKit, preferences: preferences.value, updates: updates)
            } label: {
                Label("Jetzt aktualisieren", systemImage: "arrow.clockwise")
            }
            if let last = model.lastRefreshDate {
                Text("Zuletzt aktualisiert \(last, style: .time)")
                    .font(.caption).foregroundColor(.secondary)
            }
        }
    }

    private var calendarSection: some View {
        Section(header: Text("Apple Kalender & Erinnerungen")) {
            permissionRow(title: "Kalender", state: eventKit.calendarAccess)
            permissionRow(title: "Erinnerungen", state: eventKit.remindersAccess)
            if eventKit.hasIncompleteAccess {
                Text("Erlaube Famical den Lesezugriff auf \(eventKit.missingPermissionNames), damit beide Datenarten angezeigt werden.")
                    .font(.footnote).foregroundColor(.secondary)
                HStack {
                    Button("Verbinden") { requestEventKitAccess() }
                        .buttonStyle(.borderedProminent)
                    Button("Einstellungen öffnen") { openAppSettings() }
                        .buttonStyle(.bordered)
                }
            } else {
                Button("Neu laden") { eventKit.loadSources() }
            }
            if eventKit.hasAnyReadAccess {
                if eventKit.sources.isEmpty {
                    Text("Keine Kalender oder Erinnerungslisten gefunden.").foregroundColor(.secondary)
                }
                ForEach(eventKit.sources) { source in
                    HStack(spacing: 8) {
                        Toggle(isOn: sourceBinding(source)) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(source.title)
                                Text(source.kind == .event ? "Kalender" : "Erinnerungsliste")
                                    .font(.caption).foregroundColor(.secondary)
                            }
                        }
                        Menu {
                            ForEach(preferences.value.members) { member in
                                Button {
                                    toggleAssignment(member.id, sourceID: source.id)
                                } label: {
                                    if (preferences.value.sourceAssignments[source.id] ?? ["all"]).contains(member.id) {
                                        Label(member.name, systemImage: "checkmark")
                                    } else {
                                        Text(member.name)
                                    }
                                }
                            }
                        } label: {
                            Image(systemName: "person.crop.circle.badge.checkmark").font(.title3)
                                .accessibilityLabel("Standardpersonen für \(source.title)")
                        }
                        .disabled(isDisabled(source))
                    }
                }
            } else {
                Text("Kalender und Erinnerungen bleiben auf diesem iPad. Famical sendet keine Daten an einen Server.")
                    .font(.footnote).foregroundColor(.secondary)
            }
        }
    }

    private func permissionRow(title: String, state: EventKitService.PermissionState) -> some View {
        HStack {
            Label(title, systemImage: state.canRead ? "checkmark.circle.fill" : "xmark.circle")
                .foregroundColor(state.canRead ? .primary : .secondary)
            Spacer()
            Text(state.description).font(.caption).foregroundColor(.secondary)
        }
    }

    private func requestEventKitAccess() {
        eventKit.requestAccess { shouldOpenSettings in
            eventKit.loadSources()
            if shouldOpenSettings { openAppSettings() }
        }
    }

    private func openAppSettings() {
        guard let url = URL(string: UIApplication.openSettingsURLString) else { return }
        UIApplication.shared.open(url)
    }

    private var familySection: some View {
        Section(header: Text("Familie")) {
            Toggle("Personen automatisch aus Titel und Notizen erkennen", isOn: binding(\.automaticPersonMatching))
            ForEach(preferences.value.members) { member in
                if let index = preferences.value.members.firstIndex(where: { $0.id == member.id }) {
                    VStack(alignment: .leading, spacing: 7) {
                        HStack(spacing: 8) {
                            Circle().fill(Color(hex: member.color)).frame(width: 11, height: 11)
                            TextField("Name", text: memberBinding(at: index, keyPath: \.name))
                            if index > 0 {
                                Button { moveMember(from: index, to: index - 1) } label: {
                                    Image(systemName: "arrow.up").font(.caption)
                                }.buttonStyle(.borderless)
                            }
                            if index < preferences.value.members.count - 1 {
                                Button { moveMember(from: index, to: index + 1) } label: {
                                    Image(systemName: "arrow.down").font(.caption)
                                }.buttonStyle(.borderless)
                            }
                        }
                        HStack(spacing: 8) {
                            TextField("#Farbe", text: memberBinding(at: index, keyPath: \.color))
                                .textInputAutocapitalization(.characters)
                                .autocorrectionDisabled()
                                .frame(maxWidth: 120)
                            TextField("Aliase, durch Komma getrennt",
                                      text: Binding(get: { member.aliases.joined(separator: ", ") },
                                                    set: { preferences.value.members[index].aliases = $0.split(separator: ",").map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty } }))
                                .autocorrectionDisabled()
                        }
                        .font(.caption)
                    }
                    .padding(.vertical, 4)
                }
            }
            Text("Beispiele: Adrian + Keno: Schwimmkurs · [Papa, Sienna] Kinderarzt · #mama").font(.caption).foregroundColor(.secondary)
        }
    }

    private var displaySection: some View {
        Section(header: Text("Anzeige & Wand-Modus")) {
            Toggle("Gemeinsame Termine in Personen-Zeilen anzeigen", isOn: binding(\.showSharedEventsInPeopleRows))
            Toggle("Erinnerungen ohne Datum anzeigen", isOn: binding(\.showUndatedReminders))
            Text("Erinnerungen mit Fälligkeitsdatum werden immer angezeigt, auch ohne Uhrzeit.")
                .font(.footnote).foregroundColor(.secondary)
            Toggle("Shopping-Budget anzeigen", isOn: binding(\.showShoppingBudget))
            if preferences.value.showShoppingBudget {
                Text("In einer aktivierten Liste genau eine offene Erinnerung „shopping“ anlegen. In die Notiz nur den Restbetrag eintragen, z. B. 127,35 €. Kein Datum nötig. Nach 30 Stunden gilt der Stand als veraltet.")
                    .font(.footnote).foregroundColor(.secondary)
            }
            Toggle("Display wachhalten", isOn: binding(\.keepScreenAwake))
            Picker("Automatisch aktualisieren", selection: binding(\.refreshMinutes)) {
                Text("15 Min").tag(15)
                Text("30 Min").tag(30)
                Text("60 Min").tag(60)
            }
            Toggle("Dunkles Design", isOn: binding(\.darkMode))
            Toggle("Demo-Modus", isOn: binding(\.demoMode))
        }
    }

    private var updateSection: some View {
        Section(header: Text("App & Updates")) {
            HStack {
                Text("Version")
                Spacer()
                Text("\(Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "—") (\(Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "—"))")
                    .foregroundColor(.secondary)
            }
            Button {
                Task { await updates.check() }
            } label: {
                HStack {
                    Text("Nach App-Update suchen")
                    Spacer()
                    if updates.isChecking { ProgressView() }
                }
            }
            if let error = updates.errorMessage { Text(error).font(.footnote).foregroundColor(.red) }
            if let version = updates.latestVersion, updates.updateAvailable {
                Text("Version \(version.version) ist verfügbar.").font(.footnote)
                Link("Release öffnen", destination: version.downloadURL)
                HStack {
                    Button("SideStore") { openStore("sidestore://source?url=\(updates.sourceURL.absoluteString)") }
                    Button("AltStore") { openStore("altstore://source?url=\(updates.sourceURL.absoluteString)") }
                }
            }
            Button {
                UIPasteboard.general.string = updates.sourceURL.absoluteString
            } label: {
                Label("Source-URL kopieren", systemImage: "doc.on.doc")
            }
            Text(updates.sourceURL.absoluteString).font(.caption2).foregroundColor(.secondary).textSelection(.enabled)
        }
    }

    private func binding<Value>(_ keyPath: WritableKeyPath<AppPreferences, Value>) -> Binding<Value> {
        Binding(get: { preferences.value[keyPath: keyPath] },
                set: { preferences.value[keyPath: keyPath] = $0 })
    }

    private func memberBinding(at index: Int, keyPath: WritableKeyPath<FamilyMember, String>) -> Binding<String> {
        Binding(get: { preferences.value.members[index][keyPath: keyPath] },
                set: { preferences.value.members[index][keyPath: keyPath] = $0 })
    }

    private func sourceBinding(_ source: CalendarSource) -> Binding<Bool> {
        Binding(get: { !preferences.value.disabledSourceIDs.contains(source.id) },
                set: { enabled in
                    if enabled { preferences.value.disabledSourceIDs.remove(source.id) }
                    else { preferences.value.disabledSourceIDs.insert(source.id) }
                })
    }

    private func isDisabled(_ source: CalendarSource) -> Bool {
        preferences.value.disabledSourceIDs.contains(source.id)
    }

    private func toggleAssignment(_ id: String, sourceID: String) {
        var assignment = preferences.value.sourceAssignments[sourceID] ?? ["all"]
        if id == "all" {
            assignment = ["all"]
        } else {
            assignment.removeAll { $0 == "all" }
            if assignment.contains(id) { assignment.removeAll { $0 == id } }
            else { assignment.append(id) }
            if assignment.isEmpty { assignment = ["all"] }
        }
        preferences.value.sourceAssignments[sourceID] = assignment
    }

    private func moveMember(from source: Int, to destination: Int) {
        var members = preferences.value.members
        let member = members.remove(at: source)
        members.insert(member, at: destination)
        preferences.value.members = members
    }

    private func openStore(_ url: String) {
        guard let storeURL = URL(string: url) else { return }
        UIApplication.shared.open(storeURL)
    }
}
