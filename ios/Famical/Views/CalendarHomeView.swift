import SwiftUI
import UIKit
import Combine

private extension SpecialOccasion {
    var isWasteBin: Bool {
        if case .wasteBin = self { return true }
        return false
    }

    var textColor: Color { isWasteBin ? .primary : .white }
}

private extension SpecialOccasion.WasteBin {
    var iconColors: (foreground: Color, background: Color)? {
        switch self {
        case .blue: return (Color(hex: "#095BC8"), .white)
        case .yellow: return (Color(hex: "#FFDA00"), Color(hex: "#302618"))
        case .black: return (.black, .white)
        case .unspecified: return nil
        }
    }
}

struct CalendarHomeView: View {
    @EnvironmentObject private var preferences: PreferencesStore
    @EnvironmentObject private var eventKit: EventKitService
    @EnvironmentObject private var updates: UpdateService
    @EnvironmentObject private var model: CalendarViewModel
    @EnvironmentObject private var weather: WeatherService
    @EnvironmentObject private var wolfmon: WolfmonService
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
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
                statusBar
            }
            .padding(.horizontal, 12)
            .background(Color(uiColor: UIColor { traits in
                traits.userInterfaceStyle == .dark ? UIColor(red: 0.09, green: 0.13, blue: 0.15, alpha: 1) : UIColor(red: 0.969, green: 0.961, blue: 0.941, alpha: 1)
            }).ignoresSafeArea())
            .navigationBarHidden(true)
            .sheet(isPresented: $showingSettings, onDismiss: { refreshWolfmon() }) {
                SettingsView()
                    .environmentObject(preferences)
                    .environmentObject(eventKit)
                    .environmentObject(updates)
                    .environmentObject(model)
                    .environmentObject(weather)
                    .environmentObject(wolfmon)
            }
            .onReceive(ticker) { _ in
                model.tick()
                refreshWolfmon()
                let refreshInterval = TimeInterval(max(1, preferences.value.refreshMinutes) * 60)
                if let lastRefreshDate = model.lastRefreshDate,
                   model.now.timeIntervalSince(lastRefreshDate) >= refreshInterval {
                    refresh()
                }
            }
            .onReceive(eventChanges) { _ in refresh() }
            .onChange(of: scenePhase) { phase in if phase == .active { eventKit.refreshAuthorizationState(); refresh(); refreshWolfmon(force: true) } }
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
            .onChange(of: preferences.value.showShoppingBudget) { _ in refresh() }
            .onChange(of: preferences.value.disabledSourceIDs) { _ in refresh() }
            .onChange(of: preferences.value.demoMode) { _ in refresh(); refreshWolfmon() }
            .onChange(of: preferences.value.showWolfmonStatus) { _ in
                // While Settings is open the address may still be incomplete; onDismiss refreshes then.
                if !showingSettings { refreshWolfmon() }
            }
            .onChange(of: preferences.value.members) { _ in model.prunePersonFilter(members: preferences.value.members) }
            .onAppear {
                if let range = CalendarRange.allCases.first(where: { $0.rawValue == preferences.value.dateRange }) {
                    model.selectedRange = range
                }
                if let display = CalendarDisplay.allCases.first(where: { $0.rawValue == preferences.value.defaultView }) {
                    model.selectedDisplay = display
                }
                model.prunePersonFilter(members: preferences.value.members)
                refresh()
                weather.refresh()
                refreshWolfmon()
            }
        }
        .navigationViewStyle(.stack)
    }

    private var header: some View {
        VStack(spacing: horizontalSizeClass == .regular ? 0 : 4) {
            HStack(spacing: 6) {
                Image(systemName: "calendar")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundColor(.white)
                    .frame(width: 28, height: 28)
                    .background(Color(red: 0.09, green: 0.17, blue: 0.21))
                    .cornerRadius(9)
                Text("Famical")
                    .font(.system(size: horizontalSizeClass == .regular ? 19 : 18, weight: .bold, design: .rounded))
                    .lineLimit(1)
                    .fixedSize()
                Text(model.monthTitle)
                    .font(.system(size: horizontalSizeClass == .regular ? 15 : 14, weight: .regular))
                    .foregroundColor(.secondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                    .layoutPriority(-1)
                if preferences.value.demoMode || !eventKit.hasAnyReadAccess {
                    Text("DEMO")
                        .font(.system(size: 9, weight: .bold))
                        .foregroundColor(.orange)
                        .lineLimit(1)
                }
                if horizontalSizeClass == .regular {
                    filterStrip.frame(maxWidth: .infinity, alignment: .leading)
                }
                Spacer(minLength: 2)
                Text(model.now, style: .time)
                    .font(.system(size: horizontalSizeClass == .regular ? 17 : 15, weight: .semibold, design: .rounded).monospacedDigit())
                    .lineLimit(1)
                    .fixedSize()
                Button(action: manualRefresh) {
                    Image(systemName: "arrow.clockwise")
                        .font(.system(size: 14, weight: .semibold))
                        .frame(width: 30, height: 30)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Aktualisieren")
                Button { showingSettings = true } label: {
                    Image(systemName: "gearshape")
                        .font(.system(size: 15, weight: .semibold))
                        .frame(width: 30, height: 30)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Einstellungen")
            }
            .frame(height: horizontalSizeClass == .regular ? 52 : 42)
            if horizontalSizeClass != .regular {
                filterStrip.frame(height: 34)
            }
        }
    }

    private var filterStrip: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 5) {
                filterChip(title: "Alle", color: "#4A8D87",
                           isActive: model.personFilter.isAll) {
                    model.personFilter.toggleAll()
                }
                ForEach(preferences.value.members.filter { $0.id != "all" }) { member in
                    filterChip(title: member.name, color: member.color,
                               isActive: !model.personFilter.isAll && model.personFilter.memberIDs.contains(member.id)) {
                        model.togglePersonFilter(member.id, members: preferences.value.members)
                    }
                }
                Rectangle()
                    .fill(Color.primary.opacity(0.18))
                    .frame(width: 1, height: 22)
                    .padding(.horizontal, 3)
                HStack(spacing: 2) {
                    ForEach(ItemTypeFilter.allCases) { type in
                        Button {
                            model.itemTypeFilter = type
                        } label: {
                            Text(type.rawValue)
                                .font(.system(size: horizontalSizeClass == .regular ? 12 : 11, weight: .semibold))
                                .lineLimit(1)
                                .fixedSize()
                                .padding(.horizontal, 8)
                                .padding(.vertical, 6)
                                .foregroundColor(model.itemTypeFilter == type ? .white : .secondary)
                                .background(model.itemTypeFilter == type ? Color.accentColor : Color.primary.opacity(0.06))
                                .clipShape(Capsule())
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            .padding(.horizontal, 1)
        }
    }

    private func filterChip(title: String, color: String, isActive: Bool,
                            action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: horizontalSizeClass == .regular ? 12 : 11, weight: .bold))
                .lineLimit(1)
                .fixedSize()
                .padding(.horizontal, 9)
                .padding(.vertical, 6)
                .foregroundColor(isActive ? .white : Color(hex: color))
                .background(isActive ? Color(hex: color) : Color(hex: color).opacity(0.08))
                .overlay(Capsule().stroke(Color(hex: color).opacity(isActive ? 0 : 0.38), lineWidth: 1))
                .clipShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title)
        .accessibilityAddTraits(isActive ? .isSelected : [])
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
            let columnWidths = CalendarColumnLayout.widths(for: model.visibleDays,
                                                            range: model.selectedRange,
                                                            availableWidth: geometry.size.width,
                                                            today: model.now)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 0) {
                    ForEach(Array(model.visibleDays.enumerated()), id: \.offset) { index, day in
                        dayColumn(day, items: items, today: Calendar.famical.isDate(day, inSameDayAs: model.now),
                                  columnWidth: columnWidths[index])
                            .frame(width: columnWidths[index])
                    }
                }
            }
            .background(Color(uiColor: .secondarySystemGroupedBackground))
            .clipShape(RoundedRectangle(cornerRadius: 16))
            .overlay(RoundedRectangle(cornerRadius: 16).stroke(Color.primary.opacity(0.1)))
        }
    }

    private func dayColumn(_ date: Date, items: [FamicalItem], today: Bool, columnWidth: CGFloat) -> some View {
        let occurringItems = items.filter { !$0.isReminder && $0.occurs(on: date) }
        let birthdays = occurringItems.filter(\.isBirthday)
        let dayItems = occurringItems.filter { !$0.isBirthday }
        let headerOccasionItems = dayItems.filter {
            $0.specialOccasion != nil && ($0.allDay || $0.isMultiDay)
        }.sorted { $0.start < $1.start }
        let headerOccasionIDs = Set(headerOccasionItems.map(\.id))
        let spanning = dayItems.filter { $0.isMultiDay && !headerOccasionIDs.contains($0.id) }.sorted { $0.start < $1.start }
        let regularEvents = dayItems.filter { !$0.isMultiDay }
        let allDayEvents = regularEvents.filter { $0.allDay && !headerOccasionIDs.contains($0.id) }.sorted { $0.start < $1.start }
        let dayReminders = items.filter {
            ReminderTimeline.isVisible($0, on: date, today: model.now)
        }
        let pinnedReminders = dayReminders.filter {
            ReminderTimeline.isPinned($0, on: date, today: model.now)
        }.sorted { $0.start < $1.start }
        let timedReminders = dayReminders.filter {
            ReminderTimeline.isTimed($0, on: date)
        }
        let timedEvents = regularEvents.filter { !$0.allDay } + headerOccasionItems.filter { !$0.allDay }
        let timedItems = (timedEvents + timedReminders).sorted { lhs, rhs in
            let lhsBeforeDivider = lhs.isBeforeNowDivider(at: model.now)
            let rhsBeforeDivider = rhs.isBeforeNowDivider(at: model.now)
            if lhsBeforeDivider != rhsBeforeDivider { return lhsBeforeDivider }
            return lhs.start < rhs.start
        }
        let nowDividerIndex = NowDivider.insertionIndex(in: timedItems, at: model.now)
        return VStack(alignment: .leading, spacing: 0) {
            dayHeader(date: date, today: today, columnWidth: columnWidth,
                      primaryOccasion: SpecialOccasion.primary(from: occurringItems + dayReminders),
                      occasionItems: headerOccasionItems)

            if !birthdays.isEmpty {
                VStack(spacing: 5) {
                    ForEach(birthdays) { item in birthdayCard(item) }
                }
                .padding(.horizontal, 7)
                .padding(.top, 6)
                .padding(.bottom, 2)
            }

            ScrollViewReader { proxy in
                ScrollView(.vertical, showsIndicators: false) {
                    VStack(alignment: .leading, spacing: 6) {
                        ForEach(spanning) { item in itemDisplayCard(item, compact: true, day: date) }
                        ForEach(allDayEvents) { item in itemDisplayCard(item, compact: true, day: date) }
                        ForEach(pinnedReminders) { item in itemCard(item, compact: true, day: date) }
                        if dayItems.isEmpty && dayReminders.isEmpty && birthdays.isEmpty {
                            Text("Keine Termine").font(.system(size: horizontalSizeClass == .regular ? 16 : 14)).foregroundColor(.secondary).frame(maxWidth: .infinity).padding(.top, 22)
                        }
                        ForEach(0...timedItems.count, id: \.self) { index in
                            if today && index == nowDividerIndex {
                                nowDivider.id("famical-now-divider")
                            }
                            if index < timedItems.count {
                                let item = timedItems[index]
                                itemCard(item, compact: false, day: date)
                            }
                        }
                    }
                    .padding(7)
                }
                .onAppear {
                    if today { scheduleScrollToNowDivider(using: proxy) }
                }
                .onChange(of: scenePhase) { phase in
                    if today && phase == .active { scheduleScrollToNowDivider(using: proxy) }
                }
                .onChange(of: nowDividerIndex) { _ in
                    if today { scheduleScrollToNowDivider(using: proxy) }
                }
                .onChange(of: timedItems.isEmpty) { isEmpty in
                    if today && !isEmpty { scheduleScrollToNowDivider(using: proxy) }
                }
                .onChange(of: model.lastRefreshDate) { _ in
                    if today { scheduleScrollToNowDivider(using: proxy) }
                }
            }
        }
        .overlay(alignment: .trailing) { Rectangle().fill(Color.primary.opacity(0.08)).frame(width: 1) }
    }

    private func dayHeader(date: Date, today: Bool, columnWidth: CGFloat,
                           primaryOccasion: SpecialOccasion?, occasionItems: [FamicalItem]) -> some View {
        let abbreviated = horizontalSizeClass == .regular ? columnWidth < 175 : columnWidth < 195
        return VStack(alignment: .leading, spacing: 5) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(date.formatted(.dateTime.day()))
                    .font(.system(size: horizontalSizeClass == .regular ? 26 : 24, weight: .bold))
                    .lineLimit(1)
                    .fixedSize()
                Text(model.formatWeekday(date, abbreviated: abbreviated).replacingOccurrences(of: ".", with: ""))
                    .font(.system(size: horizontalSizeClass == .regular ? 16 : 12, weight: .medium))
                    .lineLimit(1)
                    .minimumScaleFactor(0.72)
                    .frame(maxWidth: .infinity, alignment: .leading)
                weatherBadge(for: date, today: today, themeColor: primaryOccasion?.textColor,
                             compact: horizontalSizeClass != .regular || columnWidth < 175)
            }
            if let primaryOccasion {
                HStack(spacing: 5) {
                    occasionIcon(primaryOccasion, size: 14)
                    Text(primaryOccasion.title)
                        .font(.system(size: 11, weight: .heavy))
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                    Spacer(minLength: 0)
                }
                .foregroundColor(primaryOccasion.textColor.opacity(0.94))
            }
            ForEach(occasionItems) { item in
                specialOccasionBanner(item, on: date)
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background {
            if let primaryOccasion {
                occasionGradient(for: primaryOccasion)
            } else {
                today ? Color.orange.opacity(0.12) : Color.clear
            }
        }
        .overlay(alignment: .topTrailing) {
            if let primaryOccasion {
                Image(systemName: primaryOccasion.symbol)
                    .font(.system(size: 26, weight: .light))
                    .foregroundColor(.white.opacity(0.12))
                    .padding(7)
                    .allowsHitTesting(false)
            }
        }
        .overlay(alignment: .bottom) {
            Rectangle()
                .fill(primaryOccasion.map { occasionAccent(for: $0) } ?? Color.primary.opacity(0.08))
                .frame(height: primaryOccasion == nil ? 1 : 2)
        }
    }

    private func specialOccasionBanner(_ item: FamicalItem, on day: Date) -> some View {
        let occasion = item.specialOccasion ?? .vacation
        return HStack(spacing: 4) {
            occasionIcon(occasion, size: 12)
            Text(item.title)
                .font(.system(size: 12, weight: .bold))
                .lineLimit(1)
                .minimumScaleFactor(0.75)
            if item.isMultiDay, let progress = item.multiDayProgress(on: day) {
                Text("\(progress.dayIndex)/\(progress.totalDays)")
                    .font(.system(size: 10, weight: .semibold).monospacedDigit())
                    .lineLimit(1)
            }
            Spacer(minLength: 0)
            occasionMemberBadges(item, foreground: occasion.textColor, background: .white.opacity(0.18), compact: true)
        }
        .foregroundColor(occasion.textColor)
        .padding(.horizontal, 6)
        .padding(.vertical, 4)
        .background {
            if occasion.isWasteBin {
                occasionGradient(for: occasion)
            } else {
                Color.white.opacity(0.14)
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 6))
    }

    @ViewBuilder
    private func occasionIcon(_ occasion: SpecialOccasion, size: CGFloat) -> some View {
        if case .wasteBin(let bin) = occasion, let colors = bin.iconColors {
            Image(systemName: occasion.symbol)
                .font(.system(size: size))
                .foregroundColor(colors.foreground)
                .frame(width: size + 6, height: size + 6)
                .background(Circle().fill(colors.background))
                .accessibilityLabel(Text(bin.rawValue))
        } else {
            Text(occasion.emoji).font(.system(size: size))
        }
    }

    private func occasionMemberBadges(_ item: FamicalItem, foreground: Color,
                                     background: Color, compact: Bool) -> some View {
        HStack(spacing: 3) {
            ForEach(item.memberIDs.filter { $0 != "all" }, id: \.self) { id in
                if let member = preferences.value.members.first(where: { $0.id == id }) {
                    Text(member.name)
                        .font(.system(size: compact ? 9 : 11, weight: .bold))
                        .foregroundColor(foreground)
                        .padding(.horizontal, compact ? 4 : 6)
                        .padding(.vertical, 2)
                        .background(background)
                        .clipShape(Capsule())
                }
            }
        }
    }

    @ViewBuilder
    private func itemDisplayCard(_ item: FamicalItem, compact: Bool, day: Date) -> some View {
        if item.isBirthday {
            birthdayCard(item, compact: compact)
        } else {
            itemCard(item, compact: compact, day: day)
        }
    }

    private func peopleView(_ items: [FamicalItem]) -> some View {
        let members = preferences.value.members
        let shared = items.filter { $0.memberIDs.count > 1 || $0.memberIDs.contains("all") }
        return GeometryReader { geometry in
            let dayColumnWidths = CalendarColumnLayout.widths(for: model.visibleDays,
                                                              range: model.selectedRange,
                                                              availableWidth: geometry.size.width - 92,
                                                              today: model.now,
                                                              minimumRegularWidth: 110,
                                                              emphasizedMinimumWidth: 160)
            ScrollView([.horizontal, .vertical], showsIndicators: true) {
                VStack(spacing: 0) {
                    matrixRow(title: "Alle", color: "#4A8D87", items: shared,
                              days: model.visibleDays, dayColumnWidths: dayColumnWidths)
                    ForEach(members.filter { $0.id != "all" }) { member in
                        let rowItems = items.filter { item in
                            item.memberIDs.contains(member.id) &&
                            (preferences.value.showSharedEventsInPeopleRows || !item.memberIDs.contains("all") && item.memberIDs.count == 1)
                        }.sorted { lhs, rhs in
                            if lhs.isBirthday != rhs.isBirthday { return lhs.isBirthday }
                            if lhs.isMultiDay != rhs.isMultiDay { return lhs.isMultiDay }
                            return lhs.start < rhs.start
                        }
                        matrixRow(title: member.name, color: member.color, items: rowItems,
                                  days: model.visibleDays, dayColumnWidths: dayColumnWidths)
                    }
                }
                .background(Color(uiColor: .secondarySystemGroupedBackground))
            }
            .clipShape(RoundedRectangle(cornerRadius: 16))
            .overlay(RoundedRectangle(cornerRadius: 16).stroke(Color.primary.opacity(0.1)))
        }
    }

    private func matrixRow(title: String, color: String, items: [FamicalItem], days: [Date],
                           dayColumnWidths: [CGFloat]) -> some View {
        HStack(spacing: 0) {
            Text(title).font(.system(size: horizontalSizeClass == .regular ? 16 : 14, weight: .bold)).foregroundColor(Color(hex: color)).padding(8)
                .frame(width: 92, alignment: .leading)
                .background(Color(uiColor: .secondarySystemGroupedBackground))
            ForEach(Array(days.enumerated()), id: \.offset) { index, day in
                VStack(alignment: .leading, spacing: 4) {
                    if title == "Alle" {
                        Text(model.formatShortDay(day))
                            .font(.system(size: horizontalSizeClass == .regular ? 14 : 12, weight: .bold))
                            .foregroundColor(.secondary)
                            .lineLimit(1)
                    }
                    ForEach(items.filter { item in
                        item.isReminder
                            ? ReminderTimeline.isVisible(item, on: day, today: model.now)
                            : item.occurs(on: day)
                    }.sorted { $0.start < $1.start }) { item in
                        itemDisplayCard(item, compact: true, day: day)
                    }
                }.padding(5).frame(width: dayColumnWidths[index], alignment: .topLeading)
                    .frame(minHeight: 84, alignment: .topLeading)
                    .overlay(alignment: .trailing) { Rectangle().fill(Color.primary.opacity(0.08)).frame(width: 1) }
            }
        }.overlay(alignment: .bottom) { Rectangle().fill(Color.primary.opacity(0.08)).frame(height: 1) }
    }

    private func timelineView(_ items: [FamicalItem]) -> some View {
        let calculatedBounds = TimelineBounds.calculate(items: items)
        let currentHour = Calendar.famical.component(.hour, from: model.now)
        let bounds = TimelineBounds(startHour: min(calculatedBounds.startHour, currentHour),
                                    endHour: max(calculatedBounds.endHour, min(24, currentHour + 1)))
        let hourHeight: CGFloat = 66
        return GeometryReader { geometry in
            let dayColumnWidths = CalendarColumnLayout.widths(for: model.visibleDays,
                                                              range: model.selectedRange,
                                                              availableWidth: geometry.size.width - 64,
                                                              today: model.now,
                                                              minimumRegularWidth: 120,
                                                              emphasizedMinimumWidth: 160)
            ScrollViewReader { proxy in
                ScrollView([.horizontal, .vertical], showsIndicators: true) {
                    timelineContent(items: items, bounds: bounds, hourHeight: hourHeight,
                                    dayColumnWidths: dayColumnWidths)
                }
                .background(Color(uiColor: .secondarySystemGroupedBackground))
                .clipShape(RoundedRectangle(cornerRadius: 16))
                .overlay(RoundedRectangle(cornerRadius: 16).stroke(Color.primary.opacity(0.1)))
                .onAppear { scheduleScrollToHour(currentHour, using: proxy) }
                .onChange(of: scenePhase) { phase in
                    if phase == .active { scheduleScrollToHour(currentHour, using: proxy) }
                }
                .onChange(of: currentHour) { hour in scheduleScrollToHour(hour, using: proxy) }
            }
        }
    }

    private func timelineContent(items: [FamicalItem], bounds: TimelineBounds, hourHeight: CGFloat,
                                 dayColumnWidths: [CGFloat]) -> some View {
        HStack(alignment: .top, spacing: 0) {
            timelineHourLabels(bounds: bounds, hourHeight: hourHeight)
            ForEach(Array(model.visibleDays.enumerated()), id: \.offset) { index, day in
                timelineDayColumn(day: day, items: items, bounds: bounds,
                                  hourHeight: hourHeight, width: dayColumnWidths[index])
            }
        }
        .padding(8)
    }

    private func timelineHourLabels(bounds: TimelineBounds, hourHeight: CGFloat) -> some View {
        VStack(spacing: 0) {
            Text("UHR").font(.system(size: horizontalSizeClass == .regular ? 14 : 12, weight: .bold)).frame(height: 62)
            ForEach(bounds.startHour..<bounds.endHour, id: \.self) { hour in
                Text(String(format: "%02d:00", hour)).font(.system(size: horizontalSizeClass == .regular ? 14 : 12)).foregroundColor(.secondary)
                    .frame(width: 48, height: hourHeight, alignment: .top)
                    .id("hour-\(hour)")
            }
        }
    }

    private func timelineDayColumn(day: Date, items: [FamicalItem], bounds: TimelineBounds,
                                   hourHeight: CGFloat, width: CGFloat) -> some View {
        let dayItems = items.filter {
            !$0.allDay && !$0.isMultiDay && $0.occurs(on: day) &&
            (!$0.isReminder || ReminderTimeline.isTimed($0, on: day))
        }
        let spanning = items.filter { !$0.isReminder && $0.isMultiDay && $0.occurs(on: day) }
            .sorted { lhs, rhs in
                if lhs.isBirthday != rhs.isBirthday { return lhs.isBirthday }
                return lhs.start < rhs.start
            }
        let pinned = timelinePinnedItems(on: day, items: items)
        let primaryOccasion = SpecialOccasion.primary(from: spanning + pinned + dayItems)

        return VStack(spacing: 0) {
            timelineDayHeader(day: day, spanning: spanning, pinned: pinned, width: width,
                              primaryOccasion: primaryOccasion)
            timelineDayGrid(day: day, items: dayItems, bounds: bounds, hourHeight: hourHeight, width: width)
        }
        .overlay(alignment: .trailing) {
            Rectangle().fill(Color.primary.opacity(0.1)).frame(width: 1)
        }
    }

    private func timelinePinnedItems(on day: Date, items: [FamicalItem]) -> [FamicalItem] {
        let allDay = items.filter { !$0.isReminder && !$0.isMultiDay && $0.allDay && $0.occurs(on: day) }
        let reminders = items.filter {
            ReminderTimeline.isVisible($0, on: day, today: model.now) &&
            ReminderTimeline.isPinned($0, on: day, today: model.now)
        }.sorted { $0.start < $1.start }
        return allDay + reminders
    }

    private func timelineDayHeader(day: Date, spanning: [FamicalItem], pinned: [FamicalItem],
                                   width: CGFloat, primaryOccasion: SpecialOccasion?) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 5) {
                Text(day.formatted(.dateTime.day()))
                    .font(.system(size: horizontalSizeClass == .regular ? 18 : 16, weight: .bold))
                Text(model.formatWeekday(day, abbreviated: true).replacingOccurrences(of: ".", with: ""))
                    .font(.system(size: horizontalSizeClass == .regular ? 14 : 12, weight: .medium))
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
                Spacer(minLength: 0)
            }
            .foregroundColor(primaryOccasion?.textColor ?? .primary)
            if let primaryOccasion {
                HStack(spacing: 4) {
                    occasionIcon(primaryOccasion, size: 10)
                    Text(primaryOccasion.title).fontWeight(.bold).lineLimit(1)
                }
                .font(.system(size: 10))
                .foregroundColor(primaryOccasion.textColor.opacity(0.95))
            }
            ForEach(spanning) { item in
                itemDisplayCard(item, compact: true, day: day)
            }
            ForEach(pinned) { item in
                itemDisplayCard(item, compact: true, day: day)
            }
        }
        .padding(.horizontal, 5)
        .padding(.vertical, 4)
        .frame(width: width, alignment: .topLeading)
        .frame(minHeight: 62, alignment: .topLeading)
        .background {
            if let primaryOccasion {
                occasionGradient(for: primaryOccasion)
            } else {
                Color.clear
            }
        }
        .overlay(alignment: .bottom) {
            if let primaryOccasion {
                Rectangle().fill(occasionAccent(for: primaryOccasion)).frame(height: 1.5)
            }
        }
    }

    private func timelineDayGrid(day: Date, items: [FamicalItem], bounds: TimelineBounds,
                                 hourHeight: CGFloat, width: CGFloat) -> some View {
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
                if item.isBirthday {
                    birthdayCard(item, compact: true)
                        .frame(width: max(0, width - 12), height: max(42, min(CGFloat(duration) * hourHeight, 160)), alignment: .topLeading)
                        .offset(y: CGFloat(hour - bounds.startHour) * hourHeight + CGFloat(minute) / 60 * hourHeight)
                } else {
                    itemDisplayCard(item, compact: true, day: day)
                        .frame(width: max(0, width - 12), height: max(42, min(CGFloat(duration) * hourHeight, 160)), alignment: .topLeading)
                        .offset(y: CGFloat(hour - bounds.startHour) * hourHeight + CGFloat(minute) / 60 * hourHeight)
                }
            }
            if Calendar.famical.isDate(day, inSameDayAs: model.now) {
                let hour = Calendar.famical.component(.hour, from: model.now)
                let minute = Calendar.famical.component(.minute, from: model.now)
                Rectangle().fill(Color.red).frame(height: 2)
                    .offset(y: CGFloat(hour - bounds.startHour) * hourHeight + CGFloat(minute) / 60 * hourHeight)
            }
        }
        .frame(width: width, height: CGFloat(bounds.endHour - bounds.startHour) * hourHeight, alignment: .topLeading)
    }

    private func itemCard(_ item: FamicalItem, compact: Bool, day: Date? = nil) -> some View {
        let occasion = item.specialOccasion
        let primaryID = item.memberIDs.contains("all") ? "all" : item.memberIDs.first
        let primary = preferences.value.members.first(where: { $0.id == primaryID })?.color ?? "#4A8D87"
        let hasSingleColor = item.memberIDs.count <= 1 || item.memberIDs.contains("all")
        let tileBackground = Color(uiColor: .tertiarySystemGroupedBackground)
            .overlay(hasSingleColor ? Color(hex: primary).opacity(colorScheme == .dark ? 0.26 : 0.20) : Color.clear)
        return HStack(alignment: .center, spacing: 6) {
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
                        .font(.system(size: 20, weight: .regular))
                        .foregroundColor(occasion?.textColor ?? Color(hex: primary)).frame(width: 28, height: 28)
                }.buttonStyle(.plain)
            }
            VStack(alignment: .leading, spacing: 3) {
                if let occasion {
                    HStack(spacing: 4) {
                        occasionIcon(occasion, size: 12)
                        Text(occasion.title)
                            .font(.system(size: 10, weight: .heavy))
                            .lineLimit(1)
                            .minimumScaleFactor(0.75)
                        Spacer(minLength: 0)
                    }
                    .foregroundColor(occasion.textColor.opacity(0.94))
                }
                HStack {
                    if item.isMultiDay && !item.isReminder,
                       let timeLabel = TimeRangeFormatter.format(item, on: day ?? item.start) {
                        Text(timeLabel).font(.system(size: horizontalSizeClass == .regular ? 15 : 13, weight: .bold))
                    } else if item.isReminder && !item.allDay {
                        Text(TimeRangeFormatter.formatTime(item.start)).font(.system(size: horizontalSizeClass == .regular ? 15 : 13, weight: .bold))
                    } else if item.allDay && !item.isReminder {
                        Text("GANZTÄGIG").font(.system(size: horizontalSizeClass == .regular ? 12 : 10, weight: .heavy))
                    }
                    if !item.isMultiDay && !item.allDay && !item.isReminder,
                       let timeLabel = TimeRangeFormatter.format(item, on: day ?? item.start) {
                        Text(timeLabel).font(.system(size: horizontalSizeClass == .regular ? 15 : 13, weight: .bold))
                    }
                    if !item.isPast(at: model.now) && item.start <= model.now && item.end > model.now && !item.isReminder && !item.allDay {
                        Text("JETZT").font(.system(size: horizontalSizeClass == .regular ? 12 : 10, weight: .heavy)).foregroundColor(.white).padding(.horizontal, 4)
                            .background(Color.orange).clipShape(Capsule())
                    }
                    Spacer(minLength: 0)
                }
                .foregroundColor(occasion?.textColor.opacity(0.9) ?? .secondary)
                Text(item.title).font(.system(size: compact ? 15 : 17, weight: .semibold))
                    .foregroundColor(occasion?.textColor ?? .primary)
                    .minimumScaleFactor(occasion?.isWasteBin == true ? 0.8 : 1)
                    .lineLimit(3).fixedSize(horizontal: false, vertical: true)
                HStack(spacing: 3) {
                    ForEach(item.memberIDs, id: \.self) { id in
                        if let member = preferences.value.members.first(where: { $0.id == id }) {
                            Text(member.name).font(.system(size: horizontalSizeClass == .regular ? 12 : 10, weight: .bold))
                                .foregroundColor(occasion?.textColor ?? Color(hex: member.color))
                                .padding(.horizontal, 6).padding(.vertical, 3)
                                .background(occasion == nil ? Color(hex: member.color).opacity(0.13) : Color.white.opacity(0.18))
                                .clipShape(Capsule())
                        }
                    }
                }
            }
        }
        .padding(7)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background {
            if let occasion {
                occasionGradient(for: occasion)
            } else {
                tileBackground
            }
        }
        .overlay {
            RoundedRectangle(cornerRadius: 8)
                .stroke(occasion.map { occasionAccent(for: $0) } ?? Color(hex: primary).opacity(hasSingleColor ? 0.3 : 0),
                        lineWidth: occasion == nil ? 1 : 1.5)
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

    private func birthdayCard(_ item: FamicalItem, compact: Bool = false) -> some View {
        let gradientColors = colorScheme == .dark
            ? [Color(hex: "#754313"), Color(hex: "#82344A")]
            : [Color(hex: "#B56A16"), Color(hex: "#C94C61")]
        let assignedMembers = item.memberIDs.filter { $0 != "all" }
        return VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 4) {
                birthdayCakeBadge(compact: true)
                    .foregroundColor(.white)
                Text("BIRTHDAY")
                    .font(.system(size: horizontalSizeClass == .regular ? 13 : 11, weight: .heavy))
                    .foregroundColor(.white.opacity(0.88))
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
                Spacer(minLength: 0)
            }
            Text(item.title)
                .font(.system(size: compact ? 15 : 17, weight: .bold))
                .foregroundColor(.white)
                .lineLimit(3)
                .fixedSize(horizontal: false, vertical: true)
            if !assignedMembers.isEmpty {
                HStack(spacing: 3) {
                    ForEach(assignedMembers, id: \.self) { id in
                        if let member = preferences.value.members.first(where: { $0.id == id }) {
                            Text(member.name)
                                .font(.system(size: horizontalSizeClass == .regular ? 12 : 10, weight: .bold))
                                .foregroundColor(.white)
                                .padding(.horizontal, 6)
                                .padding(.vertical, 3)
                                .background(Color.white.opacity(0.18))
                                .clipShape(Capsule())
                        }
                    }
                }
            }
        }
        .padding(compact ? 8 : 10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(LinearGradient(colors: gradientColors, startPoint: .topLeading, endPoint: .bottomTrailing))
        .overlay {
            RoundedRectangle(cornerRadius: 10)
                .stroke(Color(hex: colorScheme == .dark ? "#F3C66E" : "#E5AC52"), lineWidth: 1.5)
        }
        .clipShape(RoundedRectangle(cornerRadius: 10))
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Geburtstag: \(item.title)")
    }

    @ViewBuilder
    private func birthdayCakeBadge(compact: Bool) -> some View {
        if #available(iOS 16.0, *) {
            Image(systemName: "birthday.cake.fill")
                .font(.system(size: compact ? 14 : 16, weight: .semibold))
        } else {
            Text("🎂")
                .font(.system(size: compact ? 14 : 16))
        }
    }

    private func filteredItems(_ items: [FamicalItem]) -> [FamicalItem] {
        items.filter { model.matches(item: $0) }
    }

    private func occasionGradient(for occasion: SpecialOccasion) -> LinearGradient {
        let dark = colorScheme == .dark
        let pair: (String, String)
        switch occasion {
        case .christmas: pair = dark ? ("#164537", "#71333B") : ("#247A59", "#B53F43")
        case .nikolaus: pair = dark ? ("#632F35", "#805020") : ("#A74448", "#D08A35")
        case .advent: pair = dark ? ("#373B68", "#674578") : ("#555A91", "#93658F")
        case .easter: pair = dark ? ("#276451", "#577C37") : ("#3B9875", "#9CB746")
        case .halloween: pair = dark ? ("#5B261A", "#843D13") : ("#A6401B", "#E17A1F")
        case .newYear: pair = dark ? ("#1F385F", "#513B76") : ("#315F95", "#8060A7")
        case .carnival: pair = dark ? ("#652855", "#80511E") : ("#A33E82", "#D89A2C")
        case .birthday: pair = dark ? ("#754313", "#82344A") : ("#B56A16", "#C94C61")
        case .vacation: pair = dark ? ("#205D5A", "#285C78") : ("#31917F", "#398DB4")
        case .schoolBreak: pair = dark ? ("#3A633E", "#75652C") : ("#5D984E", "#B59B3C")
        case .wasteBin: pair = dark ? ("#933700", "#B44B00") : ("#FF8A14", "#FFB347")
        }
        return LinearGradient(colors: [Color(hex: pair.0), Color(hex: pair.1)],
                              startPoint: .topLeading, endPoint: .bottomTrailing)
    }

    private func occasionAccent(for occasion: SpecialOccasion) -> Color {
        switch occasion {
        case .christmas, .nikolaus, .advent: return Color(hex: "#F2D18A")
        case .easter, .vacation, .schoolBreak: return Color(hex: "#D8E9A3")
        case .halloween, .carnival: return Color(hex: "#FFC36B")
        case .newYear: return Color(hex: "#D9D0FF")
        case .birthday: return Color(hex: "#F3C66E")
        case .wasteBin: return Color(hex: colorScheme == .dark ? "#FFB65C" : "#CD5700")
        }
    }

    private func refresh() {
        model.refresh(eventKit: eventKit, preferences: preferences.value, updates: updates)
        weather.refresh()
    }

    private func manualRefresh() {
        model.refresh(eventKit: eventKit, preferences: preferences.value, updates: updates)
        weather.refresh(force: true)
        refreshWolfmon(force: true)
    }

    private var showsWolfmon: Bool {
        preferences.value.showWolfmonStatus && !preferences.value.demoMode
    }

    private func refreshWolfmon(force: Bool = false) {
        guard showsWolfmon else { return }
        let url = preferences.value.wolfmonURL
        Task { await wolfmon.refresh(urlString: url, force: force) }
    }

    @ViewBuilder private var statusBar: some View {
        let showsBudget = preferences.value.showShoppingBudget && !preferences.value.demoMode && eventKit.hasRemindersAccess
        if showsWolfmon || showsBudget {
            HStack(spacing: 10) {
                if showsWolfmon {
                    HeatPumpStatusCard(status: wolfmon.status, dashboardURL: wolfmon.dashboardURL)
                        .frame(minWidth: 0, maxWidth: .infinity, alignment: .leading)
                        .clipped()
                }
                Spacer(minLength: 8)
                if showsBudget {
                    ShoppingBudgetCard(budget: eventKit.shoppingBudget, now: model.now)
                        .layoutPriority(1)
                }
            }
            .padding(.vertical, 5)
        }
    }

    @ViewBuilder private func weatherBadge(for date: Date, today: Bool,
                                           themeColor: Color? = nil, compact: Bool = false) -> some View {
        let themed = themeColor != nil
        if let forecast = weather.forecast(for: date) {
            HStack(spacing: 4) {
                Text("\(Int(forecast.maximumTemperature.rounded()))°")
                    .font(.system(size: compact ? 13 : 19, weight: .bold))
                    .monospacedDigit()
                    .fixedSize()
                    .foregroundColor(themeColor ?? .primary)
                Image(systemName: forecast.condition.symbol)
                    .font(.system(size: compact ? 14 : 20, weight: .semibold))
                    .foregroundColor(themeColor ?? weatherColor(forecast.condition.kind))
            }
            .padding(.horizontal, themed ? 6 : 0)
            .padding(.vertical, themed ? 3 : 0)
            .background(themed ? Color.white.opacity(0.16) : Color.clear)
            .clipShape(Capsule())
            .accessibilityElement(children: .combine)
            .accessibilityLabel("Wetter am \(model.formatShortDay(date)): \(Int(forecast.maximumTemperature.rounded())) Grad")
        } else if today {
            Button {
                if weather.authorizationStatus == .denied || weather.authorizationStatus == .restricted {
                    openAppSettings()
                } else {
                    weather.requestPermission()
                }
            } label: {
                HStack(spacing: 3) {
                    if weather.isLoading {
                        ProgressView().scaleEffect(0.7)
                    } else {
                        Image(systemName: weather.errorMessage == nil ? "location" : "cloud.slash")
                            .font(.system(size: 11, weight: .semibold))
                    }
                    Text("Wetter").font(.system(size: 9, weight: .medium)).lineLimit(1)
                }
                .foregroundColor(themeColor ?? .secondary)
                .padding(.horizontal, themed ? 6 : 0)
                .padding(.vertical, themed ? 3 : 0)
                .background(themed ? Color.white.opacity(0.16) : Color.clear)
                .clipShape(Capsule())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(weather.authorizationStatus == .denied ? "Standort-Einstellungen öffnen" : "Standort für Wetter erlauben")
        } else {
            EmptyView()
        }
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
            Circle().fill(Color.orange).frame(width: 8, height: 8)
            Text(model.formatTime(model.now))
                .font(.system(size: horizontalSizeClass == .regular ? 13 : 11, weight: .bold).monospacedDigit())
                .foregroundColor(.orange)
            Rectangle().fill(Color.orange.opacity(0.85)).frame(height: 1)
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Jetzt, \(model.formatTime(model.now))")
        .padding(.vertical, 1)
    }

    private func scheduleScrollToNowDivider(using proxy: ScrollViewProxy) {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) {
            withAnimation(.easeInOut(duration: 0.25)) {
                proxy.scrollTo("famical-now-divider", anchor: UnitPoint(x: 0.5, y: 0.25))
            }
        }
    }

    private func scheduleScrollToHour(_ hour: Int, using proxy: ScrollViewProxy) {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) {
            withAnimation(.easeInOut(duration: 0.25)) {
                proxy.scrollTo("hour-\(hour)", anchor: .top)
            }
        }
    }

    private func openStore(_ url: String) {
        guard let storeURL = URL(string: url) else { return }
        UIApplication.shared.open(storeURL)
    }
}
