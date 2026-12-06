import SwiftUI
import UIKit
import Combine

struct CalendarHomeView: View {
    @EnvironmentObject private var preferences: PreferencesStore
    @EnvironmentObject private var eventKit: EventKitService
    @EnvironmentObject private var updates: UpdateService
    @EnvironmentObject private var model: CalendarViewModel
    @EnvironmentObject private var weather: WeatherService
    @Environment(\.scenePhase) private var scenePhase
    @State private var showingSettings = false
    @State private var checkedReminderID: String?
    @State private var checkedReminderItem: FamicalItem?
    @State private var checkedDemoReminderIDs: Set<String> = []
    @State private var showingUndo = false

    private let ticker = Timer.publish(every: 30, on: .main, in: .common).autoconnect()
    private let eventChanges = NotificationCenter.default.publisher(for: .famicalEventStoreDidChange)

    private var allItems: [FamicalItem] {
        model.visibleItems(eventKit: eventKit, preferences: preferences.value)
    }

    var body: some View {
        NavigationView {
            VStack(spacing: 0) {
                header
                if eventKit.hasIncompleteAccess && !preferences.value.demoMode {
                    connectBanner
                }
                if updates.updateAvailable, let version = updates.latestVersion {
                    updateBanner(version: version)
                }
                if let error = eventKit.errorMessage ?? updates.errorMessage {
                    Text(error).font(.footnote).foregroundColor(.red).padding(.horizontal)
                }
                display
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                if showingUndo {
                    HStack {
                        Text("Erinnerung erledigt")
                        Button("Rückgängig") {
                            if let item = checkedReminderItem {
                                if item.id.hasPrefix("demo-") {
                                    checkedDemoReminderIDs.remove(item.id)
                                } else {
                                    eventKit.setReminder(item, completed: false)
                                }
                            }
                            checkedReminderID = nil
                            checkedReminderItem = nil
                            showingUndo = false
                        }
                    }
                    .font(.subheadline.weight(.semibold))
                    .padding(12)
                    .background(Color.primary.opacity(0.08))
                    .cornerRadius(12)
                }
            }
            .padding(.horizontal, 12)
            .background(Color(uiColor: UIColor { traits in
                traits.userInterfaceStyle == .dark ? UIColor(red: 0.09, green: 0.13, blue: 0.15, alpha: 1) : UIColor(red: 0.969, green: 0.961, blue: 0.941, alpha: 1)
            }).ignoresSafeArea())
            .navigationBarHidden(true)
            .sheet(isPresented: $showingSettings) {
                SettingsView()
                    .environmentObject(preferences)
                    .environmentObject(eventKit)
                    .environmentObject(updates)
                    .environmentObject(model)
                    .environmentObject(weather)
            }
            .onReceive(ticker) { _ in model.tick() }
            .onReceive(eventChanges) { _ in refresh() }
            .onReceive(Timer.publish(every: Double(preferences.value.refreshMinutes * 60), on: .main, in: .common).autoconnect()) { _ in refresh() }
            .onChange(of: scenePhase) { phase in if phase == .active { eventKit.refreshAuthorizationState(); refresh() } }
            .onChange(of: model.selectedDate) { _ in refresh() }
            .onChange(of: model.selectedRange) {
                preferences.value.dateRange = $0.rawValue
                refresh()
                weather.refresh()
            }
            .onChange(of: model.selectedDisplay) { preferences.value.defaultView = $0.rawValue }
            .onChange(of: preferences.value.dateRange) { value in
                if let range = CalendarRange.allCases.first(where: { $0.rawValue == value }) { model.selectedRange = range }
            }
            .onChange(of: preferences.value.defaultView) { value in
                if let display = CalendarDisplay.allCases.first(where: { $0.rawValue == value }) { model.selectedDisplay = display }
            }
            .onChange(of: preferences.value.showUndatedReminders) { _ in refresh() }
            .onAppear {
                if let range = CalendarRange.allCases.first(where: { $0.rawValue == preferences.value.dateRange }) {
                    model.selectedRange = range
                }
                if let display = CalendarDisplay.allCases.first(where: { $0.rawValue == preferences.value.defaultView }) {
                    model.selectedDisplay = display
                }
                refresh()
                weather.refresh()
            }
        }
        .navigationViewStyle(.stack)
    }

    private var header: some View {
        HStack(spacing: 4) {
            Image(systemName: "calendar")
                .font(.system(size: 14, weight: .semibold))
                .foregroundColor(.white)
                .frame(width: 28, height: 28)
                .background(Color(red: 0.09, green: 0.17, blue: 0.21))
                .cornerRadius(9)
            Text("Famical")
                .font(.system(size: 16, weight: .bold, design: .rounded))
                .lineLimit(1)
                .fixedSize()
            Text(model.monthTitle)
                .font(.caption)
                .foregroundColor(.secondary)
                .lineLimit(1)
                .minimumScaleFactor(0.6)
                .layoutPriority(-1)
            if model.selectedPerson != "all",
               let member = preferences.value.members.first(where: { $0.id == model.selectedPerson }) {
                Text(member.name)
                    .font(.system(size: 9, weight: .semibold))
                    .lineLimit(1)
                    .padding(.horizontal, 5)
                    .padding(.vertical, 3)
                    .background(Color(hex: member.color).opacity(0.14))
                    .clipShape(Capsule())
            } else if preferences.value.demoMode || !eventKit.hasAnyReadAccess {
                Text("DEMO")
                    .font(.system(size: 9, weight: .bold))
                    .foregroundColor(.orange)
                    .lineLimit(1)
            }
            Spacer(minLength: 2)
            Text(model.now, style: .time)
                .font(.system(size: 13, weight: .semibold, design: .rounded).monospacedDigit())
                .lineLimit(1)
                .fixedSize()
            Button(action: manualRefresh) {
                Image(systemName: "arrow.clockwise")
                    .font(.system(size: 14, weight: .semibold))
                    .frame(width: 28, height: 28)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Aktualisieren")
            Button { showingSettings = true } label: {
                Image(systemName: "gearshape")
                    .font(.system(size: 15, weight: .semibold))
                    .frame(width: 28, height: 28)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Einstellungen")
        }
        .frame(height: 44)
    }

    private var connectBanner: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Image(systemName: "calendar.badge.exclamationmark")
                Text("Apple-Zugriff unvollständig").font(.subheadline.weight(.semibold))
            }
            Text("Bitte Famical Lesezugriff auf \(eventKit.missingPermissionNames) geben.")
                .font(.caption).foregroundColor(.secondary)
            HStack(spacing: 8) {
                Button("Verbinden") { requestEventKitAccess() }
                    .buttonStyle(.borderedProminent)
                Button("Einstellungen öffnen") { openAppSettings() }
                    .buttonStyle(.bordered)
            }
        }
        .padding(10).background(Color.orange.opacity(0.15)).cornerRadius(12).padding(.bottom, 7)
    }

    private func requestEventKitAccess() {
        eventKit.requestAccess { shouldOpenSettings in
            refresh()
            if shouldOpenSettings { openAppSettings() }
        }
    }

    private func openAppSettings() {
        guard let url = URL(string: UIApplication.openSettingsURLString) else { return }
        UIApplication.shared.open(url)
    }

    private func updateBanner(version: AltStoreSource.App.Version) -> some View {
        HStack(spacing: 8) {
            Text("Neue Version verfügbar: \(version.version)").font(.subheadline.weight(.semibold))
            Spacer()
            Button("SideStore") { openStore("sidestore://source?url=\(updates.sourceURL.absoluteString)") }
                .buttonStyle(.borderedProminent)
            Button("AltStore") { openStore("altstore://source?url=\(updates.sourceURL.absoluteString)") }
                .buttonStyle(.bordered)
            Link("GitHub Release", destination: version.downloadURL).font(.subheadline)
        }.padding(9).background(Color.green.opacity(0.14)).cornerRadius(12).padding(.bottom, 7)
    }

    @ViewBuilder private var display: some View {
        let filtered = filteredItems(allItems)
        switch model.selectedDisplay {
        case .columns:
            columnsView(filtered)
        case .people:
            peopleView(filtered)
        case .timeline:
            timelineView(filtered)
        }
    }

    private func columnsView(_ items: [FamicalItem]) -> some View {
        GeometryReader { geometry in
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 0) {
                    ForEach(Array(model.visibleDays.enumerated()), id: \.offset) { _, day in
                        dayColumn(day, items: items, today: Calendar.famical.isDate(day, inSameDayAs: model.now))
                            .frame(width: Calendar.famical.isDate(day, inSameDayAs: model.now)
                                   ? max(205, geometry.size.width * 0.24)
                                   : max(125, geometry.size.width * 0.14))
                    }
                }
            }
            .background(Color(uiColor: .secondarySystemGroupedBackground))
            .clipShape(RoundedRectangle(cornerRadius: 16))
            .overlay(RoundedRectangle(cornerRadius: 16).stroke(Color.primary.opacity(0.1)))
        }
    }

    private func dayColumn(_ date: Date, items: [FamicalItem], today: Bool) -> some View {
        let occurringItems = items.filter { !$0.isReminder && $0.occurs(on: date) }
        let birthdays = occurringItems.filter(\.isBirthday)
        let dayItems = occurringItems.filter { !$0.isBirthday }
        let spanning = dayItems.filter(\.isMultiDay).sorted { $0.start < $1.start }
        let regularEvents = dayItems.filter { !$0.isMultiDay }
        let allDayEvents = regularEvents.filter(\.allDay).sorted { $0.start < $1.start }
        let timedEvents = regularEvents.filter { !$0.allDay }.sorted { lhs, rhs in
            let lhsIsPast = lhs.isPast(at: model.now)
            let rhsIsPast = rhs.isPast(at: model.now)
            if lhsIsPast != rhsIsPast { return lhsIsPast }
            return lhs.start < rhs.start
        }
        let nowDividerIndex = NowDivider.insertionIndex(in: timedEvents, at: model.now)
        let todayStart = Calendar.famical.startOfDay(for: model.now)
        let reminders = items.filter { item in
            guard item.isReminder else { return false }
            if today {
                return item.start < todayStart || Calendar.famical.isDate(item.start, inSameDayAs: date)
            }
            return Calendar.famical.isDate(item.start, inSameDayAs: date)
        }
        return VStack(alignment: .leading, spacing: 0) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(model.formatWeekday(date)).font(.caption).foregroundColor(.secondary)
                    Text(date.formatted(.dateTime.day())).font(.title2.bold())
                }
                Spacer(minLength: 3)
                if today { weatherBadge }
            }.padding(10).frame(maxWidth: .infinity, alignment: .leading)
                .background(today ? Color.orange.opacity(0.12) : Color.clear)
            ScrollView(.vertical, showsIndicators: false) {
                VStack(alignment: .leading, spacing: 6) {
                    ForEach(birthdays) { item in itemCard(item, compact: true, day: date) }
                    ForEach(spanning) { item in itemCard(item, compact: true, day: date) }
                    ForEach(allDayEvents) { item in itemCard(item, compact: true, day: date) }
                    if today && !reminders.isEmpty {
                        Text("ERINNERUNGEN").font(.caption2.weight(.heavy)).foregroundColor(.secondary)
                        ForEach(reminders) { item in itemCard(item, compact: true, day: date) }
                    } else if !today && !reminders.isEmpty {
                        Text("ERINNERUNGEN").font(.caption2.weight(.heavy)).foregroundColor(.secondary)
                        ForEach(reminders) { item in itemCard(item, compact: true, day: date) }
                    }
                    if dayItems.isEmpty && reminders.isEmpty && birthdays.isEmpty {
                        Text("Keine Termine").font(.caption).foregroundColor(.secondary).frame(maxWidth: .infinity).padding(.top, 22)
                    }
                    let nextItemID = today ? timedEvents.first(where: { !$0.isPast(at: model.now) })?.id : nil
                    ForEach(0...timedEvents.count, id: \.self) { index in
                        if today && index == nowDividerIndex {
                            nowDivider
                        }
                        if index < timedEvents.count {
                            let item = timedEvents[index]
                            itemCard(item, compact: false, next: item.id == nextItemID, day: date)
                        }
                    }
                }.padding(7)
            }
        }
        .overlay(alignment: .trailing) { Rectangle().fill(Color.primary.opacity(0.08)).frame(width: 1) }
    }

    private func peopleView(_ items: [FamicalItem]) -> some View {
        let members = preferences.value.members
        let shared = items.filter { $0.memberIDs.count > 1 || $0.memberIDs.contains("all") }
        return ScrollView([.horizontal, .vertical], showsIndicators: true) {
            VStack(spacing: 0) {
                matrixRow(title: "Alle", color: "#4A8D87", date: nil, items: shared, days: model.visibleDays)
                ForEach(members.filter { $0.id != "all" }) { member in
                    let rowItems = items.filter { item in
                        item.memberIDs.contains(member.id) &&
                        (preferences.value.showSharedEventsInPeopleRows || !item.memberIDs.contains("all") && item.memberIDs.count == 1)
                    }.sorted { lhs, rhs in
                        if lhs.isBirthday != rhs.isBirthday { return lhs.isBirthday }
                        if lhs.isMultiDay != rhs.isMultiDay { return lhs.isMultiDay }
                        return lhs.start < rhs.start
                    }
                    matrixRow(title: member.name, color: member.color, date: nil, items: rowItems, days: model.visibleDays)
                }
            }
            .background(Color(uiColor: .secondarySystemGroupedBackground))
        }
        .clipShape(RoundedRectangle(cornerRadius: 16))
        .overlay(RoundedRectangle(cornerRadius: 16).stroke(Color.primary.opacity(0.1)))
    }

    private func matrixRow(title: String, color: String, date: Date?, items: [FamicalItem], days: [Date]) -> some View {
        HStack(spacing: 0) {
            Text(title).font(.caption.weight(.bold)).foregroundColor(Color(hex: color)).frame(width: 92, alignment: .leading).padding(8)
                .background(Color(uiColor: .secondarySystemGroupedBackground))
            ForEach(Array(days.enumerated()), id: \.offset) { _, day in
                VStack(alignment: .leading, spacing: 4) {
                    if title == "Alle" {
                        Text(model.formatShortDay(day)).font(.caption2.weight(.bold)).foregroundColor(.secondary)
                    }
                    ForEach(items.filter { !$0.isReminder && $0.occurs(on: day) }) { item in
                        itemCard(item, compact: true, day: day)
                    }
                }.frame(width: 142, alignment: .topLeading).frame(minHeight: 84, alignment: .topLeading).padding(5)
                    .overlay(alignment: .trailing) { Rectangle().fill(Color.primary.opacity(0.08)).frame(width: 1) }
            }
        }.overlay(alignment: .bottom) { Rectangle().fill(Color.primary.opacity(0.08)).frame(height: 1) }
    }

    private func timelineView(_ items: [FamicalItem]) -> some View {
        let bounds = TimelineBounds.calculate(items: items)
        let hourHeight: CGFloat = 66
        return ScrollView([.horizontal, .vertical], showsIndicators: true) {
            timelineContent(items: items, bounds: bounds, hourHeight: hourHeight)
        }.background(Color(uiColor: .secondarySystemGroupedBackground))
            .clipShape(RoundedRectangle(cornerRadius: 16))
            .overlay(RoundedRectangle(cornerRadius: 16).stroke(Color.primary.opacity(0.1)))
    }

    private func timelineContent(items: [FamicalItem], bounds: TimelineBounds, hourHeight: CGFloat) -> some View {
        HStack(alignment: .top, spacing: 0) {
            timelineHourLabels(bounds: bounds, hourHeight: hourHeight)
            ForEach(model.visibleDays, id: \.self) { day in
                timelineDayColumn(day: day, items: items, bounds: bounds, hourHeight: hourHeight)
            }
        }
        .padding(8)
    }

    private func timelineHourLabels(bounds: TimelineBounds, hourHeight: CGFloat) -> some View {
        VStack(spacing: 0) {
            Text("UHR").font(.caption2.bold()).frame(height: 62)
            ForEach(bounds.startHour..<bounds.endHour, id: \.self) { hour in
                Text(String(format: "%02d:00", hour)).font(.caption2).foregroundColor(.secondary)
                    .frame(width: 48, height: hourHeight, alignment: .top)
            }
        }
    }

    private func timelineDayColumn(day: Date, items: [FamicalItem], bounds: TimelineBounds, hourHeight: CGFloat) -> some View {
        let dayItems = items.filter {
            !$0.isReminder && !$0.allDay && !$0.isMultiDay && $0.occurs(on: day)
        }
        let spanning = items.filter { !$0.isReminder && $0.isMultiDay && $0.occurs(on: day) }
            .sorted { lhs, rhs in
                if lhs.isBirthday != rhs.isBirthday { return lhs.isBirthday }
                return lhs.start < rhs.start
            }
        let pinned = timelinePinnedItems(on: day, items: items)

        return VStack(spacing: 0) {
            timelineDayHeader(day: day, spanning: spanning, pinned: pinned)
            timelineDayGrid(day: day, items: dayItems, bounds: bounds, hourHeight: hourHeight)
        }
        .overlay(alignment: .trailing) {
            Rectangle().fill(Color.primary.opacity(0.1)).frame(width: 1)
        }
    }

    private func timelinePinnedItems(on day: Date, items: [FamicalItem]) -> [FamicalItem] {
        let allDay = items.filter { !$0.isReminder && !$0.isMultiDay && $0.allDay && $0.occurs(on: day) }
        let reminders = items.filter {
            $0.isReminder &&
            (Calendar.famical.isDate($0.start, inSameDayAs: day) ||
             Calendar.famical.isDate(day, inSameDayAs: model.now) &&
             $0.start < Calendar.famical.startOfDay(for: model.now))
        }
        return allDay + reminders
    }

    private func timelineDayHeader(day: Date, spanning: [FamicalItem], pinned: [FamicalItem]) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(model.formatWeekday(day, abbreviated: true)).font(.caption)
            Text(day.formatted(.dateTime.day())).font(.headline)
            ForEach(spanning) { item in
                itemCard(item, compact: true, day: day)
            }
            ForEach(pinned.prefix(2)) { item in
                itemCard(item, compact: true, day: day)
            }
        }
        .frame(width: 155, alignment: .topLeading)
        .frame(minHeight: 62, alignment: .topLeading)
        .padding(.horizontal, 5)
    }

    private func timelineDayGrid(day: Date, items: [FamicalItem], bounds: TimelineBounds, hourHeight: CGFloat) -> some View {
        ZStack(alignment: .topLeading) {
            VStack(spacing: 0) {
                ForEach(bounds.startHour..<bounds.endHour, id: \.self) { _ in
                    Rectangle().fill(Color.primary.opacity(0.04)).frame(height: hourHeight)
                        .overlay(alignment: .bottom) { Rectangle().fill(Color.primary.opacity(0.12)).frame(height: 1) }
                }
            }
            ForEach(items) { item in
                let hour = Calendar.famical.component(.hour, from: item.start)
                let minute = Calendar.famical.component(.minute, from: item.start)
                let duration = max(0.5, item.end.timeIntervalSince(item.start) / 3600)
                itemCard(item, compact: true, day: day)
                    .frame(width: 143, height: max(42, min(CGFloat(duration) * hourHeight, 160)), alignment: .topLeading)
                    .offset(y: CGFloat(hour - bounds.startHour) * hourHeight + CGFloat(minute) / 60 * hourHeight)
            }
            if Calendar.famical.isDate(day, inSameDayAs: model.now) {
                let hour = Calendar.famical.component(.hour, from: model.now)
                let minute = Calendar.famical.component(.minute, from: model.now)
                Rectangle().fill(Color.red).frame(height: 2)
                    .offset(y: CGFloat(hour - bounds.startHour) * hourHeight + CGFloat(minute) / 60 * hourHeight)
            }
        }
        .frame(width: 155, height: CGFloat(bounds.endHour - bounds.startHour) * hourHeight, alignment: .topLeading)
    }

    private func itemCard(_ item: FamicalItem, compact: Bool, next: Bool = false, day: Date? = nil) -> some View {
        let primaryID = item.memberIDs.contains("all") ? "all" : item.memberIDs.first
        let primary = preferences.value.members.first(where: { $0.id == primaryID })?.color ?? "#4A8D87"
        let hasSingleColor = item.memberIDs.count <= 1 || item.memberIDs.contains("all")
        let tileBackground = Color(uiColor: .tertiarySystemGroupedBackground)
            .overlay(hasSingleColor ? Color(hex: primary).opacity(0.14) : Color.clear)
        return HStack(alignment: .top, spacing: 6) {
            if item.isReminder {
                Button {
                    checkedReminderID = item.id
                    checkedReminderItem = item
                    if item.id.hasPrefix("demo-") {
                        checkedDemoReminderIDs.insert(item.id)
                    } else {
                        eventKit.setReminder(item, completed: true)
                    }
                    showingUndo = true
                    DispatchQueue.main.asyncAfter(deadline: .now() + 4) {
                        showingUndo = false
                        checkedReminderItem = nil
                        checkedReminderID = nil
                    }
                } label: {
                    Image(systemName: item.isCompleted || checkedDemoReminderIDs.contains(item.id) || checkedReminderID == item.id ? "checkmark.circle.fill" : "circle")
                        .foregroundColor(Color(hex: primary)).frame(width: 24, height: 30)
                }.buttonStyle(.plain)
            }
            VStack(alignment: .leading, spacing: 3) {
                HStack {
                    if item.isBirthday {
                        birthdayCakeIcon
                    }
                    if item.isMultiDay && !item.isReminder,
                       let timeLabel = TimeRangeFormatter.format(item, on: day ?? item.start) {
                        Text(timeLabel).font(.caption2.bold()).foregroundColor(.secondary)
                    } else if item.allDay && !item.isReminder {
                        Text("GANZTÄGIG").font(.system(size: 8, weight: .heavy)).foregroundColor(.secondary)
                    }
                    if !item.isMultiDay && !item.allDay && !item.isReminder,
                       let timeLabel = TimeRangeFormatter.format(item, on: day ?? item.start) {
                        Text(timeLabel).font(.caption2.bold()).foregroundColor(.secondary)
                    }
                    if !item.isPast(at: model.now) && item.start <= model.now && item.end > model.now && !item.isReminder && !item.allDay {
                        Text("JETZT").font(.system(size: 8, weight: .heavy)).foregroundColor(.white).padding(.horizontal, 4)
                            .background(Color.orange).clipShape(Capsule())
                    } else if next {
                        Text("ALS NÄCHSTES").font(.system(size: 8, weight: .heavy)).foregroundColor(.white).padding(.horizontal, 4)
                            .background(Color.green).clipShape(Capsule())
                    }
                    Spacer(minLength: 0)
                }
                Text(item.title).font(.system(size: compact ? 11 : 13, weight: .semibold)).lineLimit(3).fixedSize(horizontal: false, vertical: true)
                HStack(spacing: 3) {
                    ForEach(item.memberIDs, id: \.self) { id in
                        if let member = preferences.value.members.first(where: { $0.id == id }) {
                            Text(member.name).font(.system(size: 8, weight: .bold)).foregroundColor(Color(hex: member.color))
                                .padding(.horizontal, 4).padding(.vertical, 2).background(Color(hex: member.color).opacity(0.13)).clipShape(Capsule())
                        }
                    }
                }
            }
        }
        .padding(7)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(tileBackground)
        .overlay {
            RoundedRectangle(cornerRadius: 8)
                .stroke(Color(hex: primary).opacity(hasSingleColor ? 0.3 : 0), lineWidth: 1)
        }
        .overlay(alignment: .leading) {
            if !hasSingleColor {
                RoundedRectangle(cornerRadius: 1).fill(Color(hex: primary)).frame(width: 3)
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 8))
        .saturation(item.isPast(at: model.now) ? 0.3 : 1)
        .opacity(item.isPast(at: model.now) ? 0.48 : 1)
    }

    private func filteredItems(_ items: [FamicalItem]) -> [FamicalItem] {
        guard model.selectedPerson != "all" else { return items }
        return items.filter { $0.memberIDs.contains(model.selectedPerson) || $0.memberIDs.contains("all") }
    }

    private func refresh() {
        model.refresh(eventKit: eventKit, preferences: preferences.value, updates: updates)
        weather.refresh()
    }

    private func manualRefresh() {
        model.refresh(eventKit: eventKit, preferences: preferences.value, updates: updates)
        weather.refresh(force: true)
    }

    @ViewBuilder private var weatherBadge: some View {
        if let forecast = weather.forecast {
            VStack(spacing: 0) {
                Image(systemName: forecast.condition.symbol)
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundColor(weatherColor(forecast.condition.kind))
                Text("\(Int(forecast.maximumTemperature.rounded()))°")
                    .font(.caption2.weight(.bold))
                    .monospacedDigit()
                    .foregroundColor(.primary)
            }
            .accessibilityElement(children: .combine)
            .accessibilityLabel("Heutiges Wetter: \(Int(forecast.maximumTemperature.rounded())) Grad")
        } else {
            Button {
                if weather.authorizationStatus == .denied || weather.authorizationStatus == .restricted {
                    openAppSettings()
                } else {
                    weather.requestPermission()
                }
            } label: {
                VStack(spacing: 1) {
                    if weather.isLoading {
                        ProgressView().scaleEffect(0.7)
                    } else {
                        Image(systemName: weather.errorMessage == nil ? "location" : "cloud.slash")
                            .font(.system(size: 12, weight: .semibold))
                    }
                    Text("Wetter").font(.system(size: 8, weight: .medium))
                }
                .foregroundColor(.secondary)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(weather.authorizationStatus == .denied ? "Standort-Einstellungen öffnen" : "Standort für Wetter erlauben")
        }
    }

    private var birthdayCakeIcon: some View {
        Group {
            if #available(iOS 16.0, *) {
                Image(systemName: "birthday.cake.fill")
            } else {
                Text("🎂")
            }
        }
        .font(.caption2)
        .accessibilityLabel("Geburtstag")
    }

    private func weatherColor(_ kind: WeatherConditionKind) -> Color {
        switch kind {
        case .sun: return .orange
        case .cloud: return .secondary
        case .rain: return .blue
        case .snow: return .cyan
        case .storm: return .purple
        }
    }

    private var nowDivider: some View {
        HStack(spacing: 5) {
            Circle().fill(Color.orange).frame(width: 6, height: 6)
            Text(model.formatTime(model.now))
                .font(.system(size: 9, weight: .bold).monospacedDigit())
                .foregroundColor(.orange)
            Rectangle().fill(Color.orange.opacity(0.85)).frame(height: 1)
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Jetzt, \(model.formatTime(model.now))")
        .padding(.vertical, 1)
    }

    private func openStore(_ url: String) {
        guard let storeURL = URL(string: url) else { return }
        UIApplication.shared.open(storeURL)
    }
}
