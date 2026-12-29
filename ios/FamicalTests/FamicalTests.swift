import XCTest
import EventKit
@testable import Famical

final class FamicalTests: XCTestCase {
    func testPersonFilterSupportsAllNoneSinglesCombinationsAndPruning() {
        let available = Set(FamilyMember.defaults.map(\.id))
        var selection = PersonFilterSelection.all
        XCTAssertTrue(selection.isAll)
        XCTAssertTrue(selection.matches(memberIDs: ["all"]))
        XCTAssertTrue(selection.matches(memberIDs: ["papa"]))

        selection.toggleAll()
        XCTAssertFalse(selection.isAll)
        XCTAssertTrue(selection.memberIDs.isEmpty)
        XCTAssertFalse(selection.matches(memberIDs: ["all"]))
        selection.toggleAll()
        XCTAssertTrue(selection.isAll)

        selection.toggleMember("papa", availableMemberIDs: available)
        XCTAssertEqual(selection.memberIDs, ["papa"])
        XCTAssertTrue(selection.matches(memberIDs: ["papa", "keno"]))
        XCTAssertFalse(selection.matches(memberIDs: ["all"]))
        XCTAssertFalse(selection.matches(memberIDs: ["mama"]))

        for id in ["mama", "keno"] {
            selection.toggleMember(id, availableMemberIDs: available)
            if id == "mama" {
                XCTAssertEqual(selection.memberIDs, ["mama", "papa"])
            }
        }
        XCTAssertEqual(selection.memberIDs, ["mama", "papa", "keno"])
        selection.toggleMember("papa", availableMemberIDs: available)
        selection.toggleMember("keno", availableMemberIDs: available)
        XCTAssertEqual(selection.memberIDs, ["mama"])
        selection.toggleMember("mama", availableMemberIDs: available)
        XCTAssertTrue(selection.memberIDs.isEmpty)
        XCTAssertFalse(selection.matches(memberIDs: ["mama"]))

        selection.toggleMember("keno", availableMemberIDs: available)
        selection.toggleMember("sienna", availableMemberIDs: available)
        XCTAssertEqual(selection.memberIDs, ["keno", "sienna"])
        selection = selection.pruned(to: available.subtracting(["keno"]))
        XCTAssertEqual(selection.memberIDs, ["sienna"])
        selection.selectAll()
        XCTAssertTrue(selection.isAll)
        selection.selectNone()
        XCTAssertFalse(selection.isAll)
        XCTAssertTrue(selection.memberIDs.isEmpty)
    }

    func testItemTypeFilterAndPersonSelectionCombine() {
        let start = Date()
        let event = FamicalItem(id: "event", title: "Termin", notes: "", start: start, end: start,
                                allDay: false, memberIDs: ["mama", "papa"], isReminder: false)
        let reminder = FamicalItem(id: "reminder", title: "Erinnerung", notes: "", start: start, end: start,
                                   allDay: true, memberIDs: ["keno"], isReminder: true)
        let familyEvent = FamicalItem(id: "family", title: "Familie", notes: "", start: start, end: start,
                                      allDay: true, memberIDs: ["all"], isReminder: false)
        let model = CalendarViewModel()

        XCTAssertTrue(ItemTypeFilter.both.matches(isReminder: false))
        XCTAssertTrue(ItemTypeFilter.both.matches(isReminder: true))
        XCTAssertTrue(ItemTypeFilter.events.matches(isReminder: false))
        XCTAssertFalse(ItemTypeFilter.events.matches(isReminder: true))
        XCTAssertTrue(ItemTypeFilter.reminders.matches(isReminder: true))
        XCTAssertFalse(ItemTypeFilter.reminders.matches(isReminder: false))
        XCTAssertTrue(model.matches(item: familyEvent))

        model.togglePersonFilter("mama", members: FamilyMember.defaults)
        XCTAssertTrue(model.matches(item: event))
        XCTAssertFalse(model.matches(item: reminder))
        XCTAssertFalse(model.matches(item: familyEvent))

        model.itemTypeFilter = .events
        XCTAssertTrue(model.matches(item: event))
        XCTAssertFalse(model.matches(item: reminder))
        model.itemTypeFilter = .reminders
        XCTAssertFalse(model.matches(item: event))

        model.itemTypeFilter = .both
        model.togglePersonFilter("papa", members: FamilyMember.defaults)
        XCTAssertTrue(model.matches(item: event))
        model.personFilter.toggleAll()
        XCTAssertTrue(model.matches(item: event))
        model.personFilter.toggleAll()
        XCTAssertFalse(model.matches(item: event))
    }

    func testPersonMappingRecognizesNamesAliasesAndGroups() {
        let members = FamilyMember.defaults
        XCTAssertEqual(PersonMatcher.match(text: "Adrian + Keno: Schwimmkurs", members: members), ["adrian", "keno"])
        XCTAssertEqual(PersonMatcher.match(text: "[Papa, Sienna] Kinderarzt", members: members), ["papa", "sienna"])
        XCTAssertEqual(PersonMatcher.match(text: "Adrian + Papa + Sienna", members: members), ["adrian", "papa", "sienna"])
        XCTAssertEqual(PersonMatcher.match(text: "#mama", members: members), ["mama"])
        XCTAssertEqual(PersonMatcher.match(text: "Ich gehe los", members: members), ["papa"])
        XCTAssertEqual(PersonMatcher.match(text: "Frau Müller", members: members), ["mama"])
        XCTAssertEqual(PersonMatcher.match(text: "Alle: Ausflug", members: members), ["all"])
        XCTAssertEqual(PersonMatcher.match(text: "Schwimmkurs", members: members, defaults: ["keno"]), ["keno"])
        XCTAssertEqual(PersonMatcher.match(text: "Adrian Allergiespritze", members: members, defaults: ["mama"]), ["adrian", "mama"])
        XCTAssertEqual(PersonMatcher.match(text: "Papa passt auf Keno auf", members: members, defaults: ["papa"]), ["keno", "papa"])
        XCTAssertEqual(PersonMatcher.match(text: "Adrian Fußball", members: members, defaults: ["all"]), ["adrian"])
        XCTAssertEqual(PersonMatcher.match(text: "Zahnarzt", members: members, defaults: ["mama"]), ["mama"])
        XCTAssertEqual(PersonMatcher.match(text: "Ausflug", members: members, defaults: ["all"]), ["all"])
    }

    func testPersonMatcherHandlesEmptyUnicodeMultiwordAndPunctuationBoundaries() {
        var members = FamilyMember.defaults
        members[3].aliases.append("Änne Öberg")
        members[4].aliases.append("Straße")
        XCTAssertEqual(PersonMatcher.matchedIDs(text: "", members: members), [])
        XCTAssertEqual(PersonMatcher.matchedIDs(text: " \n\t ", members: members), [])
        XCTAssertEqual(PersonMatcher.match(text: "  \n ", members: members, defaults: ["keno"]), ["keno"])
        XCTAssertEqual(PersonMatcher.match(text: "Termin mit ÄNNE ÖBERG!", members: members), ["papa"])
        XCTAssertEqual(PersonMatcher.match(text: "(straße), bitte", members: members), ["mama"])
        XCTAssertEqual(PersonMatcher.match(text: "  #MAMA; nächste Woche ", members: members), ["mama"])

        let isolatedAlias = FamilyMember(id: "person", name: "Person", color: "#000000", aliases: ["adri"])
        XCTAssertEqual(PersonMatcher.matchedIDs(text: "adrian", members: [isolatedAlias]), [])
        XCTAssertEqual(PersonMatcher.matchedIDs(text: "adri!", members: [isolatedAlias]), ["person"])
        XCTAssertEqual(PersonMatcher.matchedIDs(text: "adriana", members: [FamilyMember.defaults[1]]), [])
        XCTAssertEqual(PersonMatcher.matchedIDs(text: "Adrian.", members: [FamilyMember.defaults[1]]), ["adrian"])
        XCTAssertEqual(PersonMatcher.matchedIDs(text: "Papa2", members: [FamilyMember.defaults[3]]), [])
    }

    func testPersonMatcherHandlesHundredsOfEventsQuickly() {
        let members = FamilyMember.defaults
        let start = Date()
        var resultCount = 0
        for index in 0..<500 {
            let matches = PersonMatcher.matchedIDs(text: "Adrian + Keno: Schwimmkurs \(index)",
                                                   members: members)
            if matches == ["adrian", "keno"] { resultCount += 1 }
        }
        XCTAssertEqual(resultCount, 500)
        XCTAssertLessThan(Date().timeIntervalSince(start), 2.0)
    }

    func testDateWindowsUseRollingRangesAndMondayWeekStart() throws {
        let calendar = Calendar.famical
        let formatter = ISO8601DateFormatter()
        formatter.timeZone = calendar.timeZone
        let date = try XCTUnwrap(formatter.date(from: "2025-02-05T12:00:00+01:00"))
        let seven = CalendarRange.sevenDays.dates(around: date, calendar: calendar)
        XCTAssertEqual(seven.count, 14)
        XCTAssertEqual(calendar.component(.day, from: seven[0]), 5)
        XCTAssertEqual(CalendarRange.threeDays.dates(around: date, calendar: calendar).count, 14)
        let week = CalendarRange.week.dates(around: date, calendar: calendar)
        XCTAssertEqual(week.count, 14)
        XCTAssertEqual(calendar.component(.weekday, from: week[0]), 2)
        XCTAssertEqual(calendar.component(.day, from: week[0]), 3)
    }

    func testEveryRangeExposesFourteenDaysAndFetchWindow() throws {
        let calendar = Calendar.famical
        let selectedDate = try XCTUnwrap(calendar.date(from: DateComponents(year: 2025, month: 2, day: 5, hour: 12)))
        let model = CalendarViewModel()
        model.selectedDate = selectedDate

        for range in CalendarRange.allCases {
            model.selectedRange = range
            XCTAssertEqual(range.dates(around: selectedDate, calendar: calendar).count, 14)
            XCTAssertEqual(model.visibleDays.count, 14)
            let window = try XCTUnwrap(range.window(around: selectedDate, calendar: calendar))
            XCTAssertEqual(calendar.dateComponents([.day], from: window.start, to: window.end).day, 14)
        }
    }

    func testThreeDayColumnWidthsFillViewportAcrossCalendarViews() throws {
        let calendar = Calendar.famical
        let today = try XCTUnwrap(calendar.date(from: DateComponents(year: 2025, month: 2, day: 5, hour: 12)))
        let days = CalendarRange.threeDays.dates(around: today, calendar: calendar)
        let columnWidths = CalendarColumnLayout.widths(for: days, range: .threeDays,
                                                       availableWidth: 390, today: today)
        XCTAssertEqual(columnWidths.count, 14)
        XCTAssertEqual(columnWidths.prefix(3).reduce(0, +), 390, accuracy: 0.0001)
        XCTAssertEqual(columnWidths[0], 130, accuracy: 0.0001)
        let peopleWidths = CalendarColumnLayout.widths(for: days, range: .threeDays,
                                                       availableWidth: 390 - 92, today: today)
        let timelineWidths = CalendarColumnLayout.widths(for: days, range: .threeDays,
                                                         availableWidth: 390 - 64, today: today)
        XCTAssertEqual(peopleWidths.prefix(3).reduce(0, +), 298, accuracy: 0.0001)
        XCTAssertEqual(timelineWidths.prefix(3).reduce(0, +), 326, accuracy: 0.0001)
    }

    func testTimelineBoundsIncludeActiveEventsAndPreserveComfortableDefaults() {
        let calendar = Calendar.famical
        let start = calendar.date(from: DateComponents(year: 2025, month: 5, day: 2, hour: 6, minute: 30))!
        let end = calendar.date(from: DateComponents(year: 2025, month: 5, day: 2, hour: 21, minute: 15))!
        let item = FamicalItem(id: "e", title: "Termin", notes: "", start: start, end: end, allDay: false, memberIDs: ["all"], isReminder: false)
        XCTAssertEqual(TimelineBounds.calculate(items: [item]), TimelineBounds(startHour: 6, endHour: 22))
        XCTAssertEqual(TimelineBounds.calculate(items: []), TimelineBounds(startHour: 7, endHour: 20))
    }

    func testVersionComparisonComparesNumericComponents() {
        XCTAssertTrue(VersionComparison.isNewer("1.10.0", than: "1.9.9"))
        XCTAssertFalse(VersionComparison.isNewer("1.2", than: "1.2.0"))
        XCTAssertFalse(VersionComparison.isNewer("1.0.0", than: "2.0.0"))
    }

    func testCalendarAndReminderPermissionsCanBeGrantedIndependently() {
        XCTAssertTrue(EventKitService.PermissionState.authorized.canRead)
        XCTAssertTrue(EventKitService.PermissionState.fullAccess.canRead)
        XCTAssertFalse(EventKitService.PermissionState.writeOnly.canRead)
        XCTAssertFalse(EventKitService.PermissionState.denied.canRead)
    }

    func testWeekdayHeadersUseGermanLocale() throws {
        let formatter = ISO8601DateFormatter()
        formatter.timeZone = Calendar.famical.timeZone
        let sunday = try XCTUnwrap(formatter.date(from: "2025-12-07T12:00:00+01:00"))
        XCTAssertEqual(CalendarViewModel().formatWeekday(sunday), "Sonntag")
        XCTAssertEqual(CalendarViewModel().formatWeekday(sunday, abbreviated: true), "So.")
    }

    func testUndatedRemindersFollowPreference() throws {
        let end = try XCTUnwrap(Calendar.famical.date(from: DateComponents(year: 2025, month: 5, day: 10)))
        XCTAssertFalse(ReminderDueDate.shouldInclude(nil, before: end, showUndatedReminders: false))
        XCTAssertTrue(ReminderDueDate.shouldInclude(nil, before: end, showUndatedReminders: true))
        XCTAssertFalse(ReminderDueDate.shouldInclude(DateComponents(year: 2025, month: 5),
                                                     before: end,
                                                     showUndatedReminders: false))
    }

    func testDateOnlyRemindersAreIncludedByDefault() throws {
        let end = try XCTUnwrap(Calendar.famical.date(from: DateComponents(year: 2025, month: 5, day: 10)))
        let dueDate = DateComponents(year: 2025, month: 5, day: 9)
        XCTAssertNil(dueDate.hour)
        XCTAssertTrue(ReminderDueDate.shouldInclude(dueDate, before: end, showUndatedReminders: false))
    }

    func testOlderPreferencesKeepOptionalReminderFeaturesDisabled() throws {
        let current = try XCTUnwrap(try JSONSerialization.jsonObject(with: JSONEncoder().encode(AppPreferences())) as? [String: Any])
        var older = current
        older.removeValue(forKey: "showUndatedReminders")
        older.removeValue(forKey: "showShoppingBudget")
        let decoded = try JSONDecoder().decode(AppPreferences.self, from: JSONSerialization.data(withJSONObject: older))
        XCTAssertFalse(decoded.showUndatedReminders)
        XCTAssertFalse(decoded.showShoppingBudget)
    }

    func testShoppingBudgetUsesOneOpenReminderOutsideCalendarFilters() {
        let store = EKEventStore()
        let shopping = EKReminder(eventStore: store)
        shopping.title = "  ShOPPinG "
        shopping.notes = "127,35 €"
        let other = EKReminder(eventStore: store)
        other.title = "Shopping mit Mama"
        let second = EKReminder(eventStore: store)
        second.title = "shopping"
        second.isCompleted = true
        var preferences = AppPreferences()
        let end = Date()

        preferences.showShoppingBudget = true
        let selection = EventKitService.selectReminders([shopping, shopping, other, second], before: end, preferences: preferences)
        XCTAssertEqual(selection.budget, .balance(Decimal(12735) / 100, updatedAt: shopping.lastModifiedDate ?? shopping.creationDate))
        XCTAssertTrue(selection.items.isEmpty)

        preferences.showUndatedReminders = true
        XCTAssertEqual(EventKitService.selectReminders([shopping, other], before: end, preferences: preferences).items, [other])
        second.isCompleted = false
        XCTAssertEqual(EventKitService.selectReminders([shopping, second], before: end, preferences: preferences).budget, .multiple)

        preferences.showShoppingBudget = false
        let disabled = EventKitService.selectReminders([shopping], before: end, preferences: preferences)
        XCTAssertEqual(disabled.budget, .missing)
        XCTAssertEqual(disabled.items, [shopping])
    }

    func testWolfmonURLNormalization() {
        XCTAssertEqual(WolfmonService.normalizedURL("  http://wolfmon.local:8787// ")?.absoluteString, "http://wolfmon.local:8787")
        XCTAssertEqual(WolfmonService.normalizedURL("https://example.com/wolfmon/")?.absoluteString, "https://example.com/wolfmon")
        for invalid in ["", "wolfmon.local:8787", "ftp://wolfmon.local", "http://", "http://wolf mon", "http://wolfmon.local?x=1"] {
            XCTAssertNil(WolfmonService.normalizedURL(invalid), invalid)
        }
    }

    @MainActor
    func testWolfmonMapsBadgeStatesAndFailures() async {
        var body = ""
        var code = 200
        var requested: URL?
        let service = WolfmonService { request in
            requested = request.url
            if code == 0 { throw URLError(.cannotConnectToHost) }
            return (Data(body.utf8), HTTPURLResponse(url: request.url!, statusCode: code, httpVersion: nil, headerFields: nil)!)
        }
        for state in ["ok", "alert", "collector_issue"] {
            body = #"{"state":"\#(state)","mode":"live","headline":"H","detail":"D","powerKw":null,"topAlert":null}"#
            await service.refresh(urlString: "http://wolfmon.local/", force: true)
            switch (state, service.status) {
            case ("ok", .ok), ("alert", .alert), ("collector_issue", .collectorIssue): break
            default: XCTFail("\(state) mapped to \(service.status)")
            }
        }
        XCTAssertEqual(requested?.absoluteString, "http://wolfmon.local/api/badge")

        body = "<html>"
        await service.refresh(urlString: "http://wolfmon.local", force: true)
        XCTAssertEqual(service.status, .unreachable("Antwort nicht lesbar"))
        code = 500
        await service.refresh(urlString: "http://wolfmon.local", force: true)
        XCTAssertEqual(service.status, .unreachable("Fehler vom Server (HTTP 500)"))
        code = 0
        await service.refresh(urlString: "http://wolfmon.local", force: true)
        XCTAssertEqual(service.status, .unreachable("Keine Verbindung"))

        await service.refresh(urlString: "not a url")
        XCTAssertEqual(service.status, .unconfigured)
        XCTAssertNil(service.dashboardURL)
    }

    @MainActor
    func testWolfmonRefetchesOnlyWhenDueForcedOrAddressChanges() async {
        var calls = 0
        let service = WolfmonService { _ in
            calls += 1
            throw URLError(.timedOut)
        }
        let start = Date()
        await service.refresh(urlString: "http://a.local", now: start)
        await service.refresh(urlString: "http://a.local", now: start.addingTimeInterval(299))
        XCTAssertEqual(calls, 1)
        await service.refresh(urlString: "http://a.local", now: start.addingTimeInterval(300))
        await service.refresh(urlString: "http://a.local", force: true, now: start.addingTimeInterval(301))
        await service.refresh(urlString: "http://b.local", now: start.addingTimeInterval(302))
        XCTAssertEqual(calls, 4)
        XCTAssertEqual(service.status, .unreachable("Zeitüberschreitung"))
    }

    func testWolfmonPreferencesDefaultToOffForExistingInstallations() throws {
        let decoded = try JSONDecoder().decode(AppPreferences.self, from: Data(#"{"showShoppingBudget":true}"#.utf8))
        XCTAssertTrue(decoded.showShoppingBudget)
        XCTAssertFalse(decoded.showWolfmonStatus)
        XCTAssertEqual(decoded.wolfmonURL, "")
    }

    func testShoppingBudgetRequiresAnUnambiguousEuroAmount() {
        let date = Date()
        for notes in ["1234,56", " 1.234,56 €\n", "1234.56 EUR"] {
            XCTAssertEqual(ShoppingBudget(notes: notes, updatedAt: date), .balance(Decimal(123456) / 100, updatedAt: date))
        }
        for notes in ["-7,30 €", "−7,30 €"] {
            XCTAssertEqual(ShoppingBudget(notes: notes, updatedAt: date), .balance(Decimal(-730) / 100, updatedAt: date))
        }
        for notes in ["", "€", "12,345", "20 € übrig", "10\n20", "1.2.3", "0,00 USD"] {
            XCTAssertEqual(ShoppingBudget(notes: notes, updatedAt: date), .invalidAmount, notes)
        }
    }

    func testShoppingBudgetThresholdsAndAgeUseTheReminderEditTime() {
        let date = Date()
        func status(_ notes: String, after seconds: TimeInterval = 0) -> ShoppingBudget.Status {
            ShoppingBudget(notes: notes, updatedAt: date).status(at: date.addingTimeInterval(seconds))
        }
        XCTAssertEqual(status("50,01"), .available)
        XCTAssertEqual(status("50"), .low)
        XCTAssertEqual(status("0,01"), .low)
        XCTAssertEqual(status("0 €"), .exhausted)
        XCTAssertEqual(status("-7,30"), .exhausted)
        XCTAssertEqual(status("50", after: 30 * 3600), .low)
        XCTAssertEqual(status("50", after: 30 * 3600 + 1), .stale)
        XCTAssertEqual(ShoppingBudget(notes: "0", updatedAt: nil).status(at: date), .unavailable)
    }

    func testBirthdayDetectionUsesTitleOrCalendarNameButNotReminders() {
        let start = Date()
        let titleBirthday = FamicalItem(id: "b1", title: "Lenas Geburtstag", notes: "", start: start, end: start, allDay: true, memberIDs: ["all"], isReminder: false)
        let calendarBirthday = FamicalItem(id: "b2", title: "Lena", notes: "", start: start, end: start, allDay: true, memberIDs: ["all"], isReminder: false, calendarTitle: "Geburtstage")
        let reminder = FamicalItem(id: "r1", title: "Geburtstag feiern", notes: "", start: start, end: start, allDay: true, memberIDs: ["all"], isReminder: true)
        XCTAssertTrue(titleBirthday.isBirthday)
        XCTAssertTrue(calendarBirthday.isBirthday)
        XCTAssertFalse(reminder.isBirthday)
    }

    func testSpecialOccasionDetectionCoversHolidaysAndTrips() {
        let cases: [(String, SpecialOccasion)] = [
            ("Weihnachten mit der Familie", .christmas),
            ("Heiligabend", .christmas),
            ("Weihnachtsmarkt", .christmas),
            ("Christmas party", .christmas),
            ("Nikolaus", .nikolaus),
            ("2. Advent", .advent),
            ("Ostersonntag", .easter),
            ("Gründonnerstag", .easter),
            ("Karfreitag", .easter),
            ("Kürbis schnitzen", .halloween),
            ("Trick or Treat", .halloween),
            ("Silvester", .newYear),
            ("Neujahr", .newYear),
            ("New Year brunch", .newYear),
            ("Karneval", .carnival),
            ("Fasching", .carnival),
            ("Rosenmontag", .carnival),
            ("Familienurlaub", .vacation),
            ("Vacation", .vacation),
            ("Reise nach Italien", .vacation),
            ("Sommerferien", .schoolBreak),
            ("Schulfrei", .schoolBreak),
            ("Geburtstag von Lena", .birthday),
            ("Birthday party", .birthday)
        ]
        for (title, expected) in cases {
            XCTAssertEqual(SpecialOccasion.detect(title: title), expected, "Failed to detect \(title)")
        }
        XCTAssertEqual(SpecialOccasion.detect(title: "Gründonnerstag"), .easter)
        XCTAssertEqual(SpecialOccasion.detect(title: "Osterferien"), .schoolBreak)
        XCTAssertEqual(SpecialOccasion.detect(title: "Weihnachtsferien"), .schoolBreak)
        XCTAssertEqual(SpecialOccasion.detect(title: "Lena", calendarTitle: "Geburtstage"), .birthday)
        XCTAssertEqual(SpecialOccasion.detect(title: "Geburtstag", calendarTitle: "Sommerferien"), .birthday)
        XCTAssertNil(SpecialOccasion.detect(title: "Weihnachten", isReminder: true))
    }

    func testWasteBinsDecorateEventsAndRemindersRegardlessOfCaseAndPlural() {
        let cases: [(String, SpecialOccasion.WasteBin)] = [
            ("Blaue Tonne", .blue),
            ("Die BLAUEN TONNEN runterbringen!", .blue),
            ("gelbe tonne rausstellen", .yellow),
            ("Abholung: GeLbE  ToNnEn", .yellow),
            ("Mülltonnen: die gelben Tonnen rausstellen", .yellow),
            ("Restabfalltonne", .black),
            ("Die RESTABFALLTONNEN rausstellen!", .black),
            ("Schwarze Tonne", .black),
            ("Die schwarzen Mülltonnen", .black),
            ("Tonne raus", .unspecified),
            ("MÜLLTONNEN", .unspecified)
        ]
        for (title, bin) in cases {
            for isReminder in [false, true] {
                XCTAssertEqual(SpecialOccasion.detect(title: title, isReminder: isReminder), .wasteBin(bin), title)
            }
        }
        XCTAssertEqual(SpecialOccasion.detect(title: "Tonnen raus", calendarTitle: "Gelbe Tonne", isReminder: true),
                       .wasteBin(.yellow))
        XCTAssertNil(SpecialOccasion.detect(title: "Regentonne kaufen"))
        XCTAssertNil(SpecialOccasion.detect(title: "Restabfalltonnendeckel ersetzen"))
        XCTAssertNil(SpecialOccasion.detect(title: "Tonnengewölbe besichtigen", isReminder: true))
    }

    func testSpecialOccasionPrimaryUsesSpecificHolidayPriority() {
        func item(_ title: String, calendarTitle: String = "", isReminder: Bool = false) -> FamicalItem {
            let date = Date()
            return FamicalItem(id: title, title: title, notes: "", start: date, end: date,
                               allDay: true, memberIDs: ["all"], isReminder: isReminder,
                               calendarTitle: calendarTitle)
        }

        XCTAssertEqual(SpecialOccasion.primary(from: [item("2. Advent"), item("Nikolaus")]), .nikolaus)
        XCTAssertEqual(SpecialOccasion.primary(from: [item("Sommerferien"), item("Geburtstag")]), .birthday)
        XCTAssertEqual(SpecialOccasion.primary(from: [item("Urlaub"), item("Heiligabend")]), .christmas)
        XCTAssertEqual(SpecialOccasion.primary(from: [item("Weihnachtsferien")]), .schoolBreak)
        XCTAssertEqual(SpecialOccasion.primary(from: [item("Tonnen"), item("Blaue Tonne", isReminder: true)]), .wasteBin(.blue))
        XCTAssertEqual(SpecialOccasion.primary(from: [item("Gelbe Tonne"), item("Geburtstag")]), .birthday)
    }

    func testMultiDayOccurrenceAndProgressRespectExclusiveMidnightEnd() throws {
        let calendar = Calendar.famical
        let start = try XCTUnwrap(calendar.date(from: DateComponents(year: 2025, month: 12, day: 6, hour: 18)))
        let midnight = try XCTUnwrap(calendar.date(from: DateComponents(year: 2025, month: 12, day: 9)))
        let item = FamicalItem(id: "multi", title: "Besuch", notes: "", start: start, end: midnight, allDay: false, memberIDs: ["all"], isReminder: false)
        let day6 = try XCTUnwrap(calendar.date(from: DateComponents(year: 2025, month: 12, day: 6)))
        let day7 = try XCTUnwrap(calendar.date(from: DateComponents(year: 2025, month: 12, day: 7)))
        let day8 = try XCTUnwrap(calendar.date(from: DateComponents(year: 2025, month: 12, day: 8)))
        let day9 = try XCTUnwrap(calendar.date(from: DateComponents(year: 2025, month: 12, day: 9)))
        XCTAssertTrue(item.isMultiDay)
        XCTAssertTrue(item.occurs(on: day6))
        XCTAssertTrue(item.occurs(on: day7))
        XCTAssertTrue(item.occurs(on: day8))
        XCTAssertFalse(item.occurs(on: day9))
        XCTAssertEqual(item.multiDayProgress(on: day6)?.dayIndex, 1)
        XCTAssertEqual(item.multiDayProgress(on: day6)?.totalDays, 3)
        XCTAssertEqual(item.multiDayProgress(on: day7)?.dayIndex, 2)
        XCTAssertEqual(item.multiDayProgress(on: day8)?.dayIndex, 3)
        XCTAssertNil(item.multiDayProgress(on: day9))
        XCTAssertEqual(TimeRangeFormatter.format(item, on: day6), "Tag 1/3 · ab 18")
        XCTAssertEqual(TimeRangeFormatter.format(item, on: day7), "Tag 2/3 · Ganztägig")

        let endAt14 = try XCTUnwrap(calendar.date(from: DateComponents(year: 2025, month: 12, day: 8, hour: 14)))
        let timedMultiDay = FamicalItem(id: "timed-multi", title: "Reise", notes: "", start: start, end: endAt14, allDay: false, memberIDs: ["all"], isReminder: false)
        XCTAssertEqual(TimeRangeFormatter.format(timedMultiDay, on: day8), "Tag 3/3 · bis 14")

        let inclusiveEnd = try XCTUnwrap(calendar.date(from: DateComponents(year: 2025, month: 12, day: 8, hour: 23, minute: 59, second: 59)))
        let throughEndOfDay = FamicalItem(id: "inclusive", title: "Besuch", notes: "", start: start, end: inclusiveEnd, allDay: false, memberIDs: ["all"], isReminder: false)
        XCTAssertTrue(throughEndOfDay.occurs(on: day8))
        XCTAssertEqual(throughEndOfDay.multiDayProgress(on: day8)?.totalDays, 3)
    }

    func testSingleDayOccurrenceIncludesInclusiveEndButNotNextDayMidnight() throws {
        let calendar = Calendar.famical
        let start = try XCTUnwrap(calendar.date(from: DateComponents(year: 2025, month: 12, day: 6, hour: 9)))
        let midnight = try XCTUnwrap(calendar.date(from: DateComponents(year: 2025, month: 12, day: 7)))
        let day6 = try XCTUnwrap(calendar.date(from: DateComponents(year: 2025, month: 12, day: 6)))
        let day7 = try XCTUnwrap(calendar.date(from: DateComponents(year: 2025, month: 12, day: 7)))
        let item = FamicalItem(id: "midnight", title: "Termin", notes: "", start: start, end: midnight, allDay: false, memberIDs: ["all"], isReminder: false)
        XCTAssertTrue(item.occurs(on: day6))
        XCTAssertFalse(item.occurs(on: day7))
        XCTAssertFalse(item.isMultiDay)
    }

    func testTimeRangeFormatterOmitsUnnecessaryZeroes() throws {
        let calendar = Calendar.famical
        func date(_ hour: Int, _ minute: Int = 0) throws -> Date {
            try XCTUnwrap(calendar.date(from: DateComponents(year: 2025, month: 12, day: 6, hour: hour, minute: minute)))
        }
        XCTAssertEqual(TimeRangeFormatter.format(start: try date(9), end: try date(10)), "9–10")
        XCTAssertEqual(TimeRangeFormatter.format(start: try date(9, 15), end: try date(10)), "9:15–10")
        XCTAssertEqual(TimeRangeFormatter.format(start: try date(9), end: try date(10, 30)), "9–10:30")
        XCTAssertEqual(TimeRangeFormatter.format(start: try date(15, 30), end: try date(16, 30)), "15:30–16:30")
        XCTAssertEqual(TimeRangeFormatter.format(start: try date(9), end: try date(9)), "9")
    }

    func testWeatherCodeMappingCoversMainConditions() {
        XCTAssertEqual(WeatherCode.condition(for: 0), WeatherCondition(symbol: "sun.max.fill", kind: .sun))
        XCTAssertEqual(WeatherCode.condition(for: 2), WeatherCondition(symbol: "cloud.sun.fill", kind: .sun))
        XCTAssertEqual(WeatherCode.condition(for: 3), WeatherCondition(symbol: "cloud.fill", kind: .cloud))
        XCTAssertEqual(WeatherCode.condition(for: 48), WeatherCondition(symbol: "cloud.fog.fill", kind: .cloud))
        XCTAssertEqual(WeatherCode.condition(for: 61), WeatherCondition(symbol: "cloud.rain.fill", kind: .rain))
        XCTAssertEqual(WeatherCode.condition(for: 86), WeatherCondition(symbol: "snowflake", kind: .snow))
        XCTAssertEqual(WeatherCode.condition(for: 99), WeatherCondition(symbol: "cloud.bolt.rain.fill", kind: .storm))
    }

    func testOpenMeteoForecastParserDecodesAndLooksUpMultipleDays() throws {
        let json = """
        {
          "daily": {
            "time": ["2025-12-06", "2025-12-07", "2025-12-08"],
            "weather_code": [0, 61, 71],
            "temperature_2m_max": [7.4, 5.2, 1.8]
          }
        }
        """
        let forecasts = try OpenMeteoForecastParser.parse(Data(json.utf8))
        func date(_ day: Int) throws -> Date {
            try XCTUnwrap(Calendar.famical.date(from: DateComponents(year: 2025, month: 12, day: day)))
        }
        XCTAssertEqual(forecasts.count, 3)
        XCTAssertEqual(forecasts[OpenMeteoForecastParser.dateKey(for: try date(7))],
                       DailyWeather(weatherCode: 61, maximumTemperature: 5.2))
        XCTAssertEqual(forecasts[OpenMeteoForecastParser.dateKey(for: try date(8))]?.condition.symbol, "snowflake")
    }

    func testTimedRemindersFollowChronologicalNowDividerWithoutBeingDimmed() throws {
        let calendar = Calendar.famical
        let now = try XCTUnwrap(calendar.date(from: DateComponents(year: 2025, month: 12, day: 6, hour: 12)))
        func reminder(_ id: String, hour: Int, minute: Int = 0) throws -> FamicalItem {
            let start = try XCTUnwrap(calendar.date(from: DateComponents(year: 2025, month: 12, day: 6, hour: hour, minute: minute)))
            return FamicalItem(id: id, title: id, notes: "", start: start, end: start,
                               allDay: false, memberIDs: ["mama"], isReminder: true)
        }
        let morning = try reminder("morning", hour: 9)
        let afternoon = try reminder("afternoon", hour: 16)
        XCTAssertTrue(morning.isBeforeNowDivider(at: now))
        XCTAssertFalse(afternoon.isBeforeNowDivider(at: now))
        XCTAssertFalse(morning.isPast(at: now))
        XCTAssertFalse(afternoon.isPast(at: now))
        XCTAssertEqual(NowDivider.insertionIndex(in: [morning, afternoon], at: now), 1)
        XCTAssertEqual(TimeRangeFormatter.formatTime(morning.start), "9")
        XCTAssertEqual(TimeRangeFormatter.formatTime(afternoon.start), "16")
    }

    func testSourceTitleProvidesDefaultPersonUnlessExplicitAssignmentExists() {
        let members = FamilyMember.defaults
        XCTAssertEqual(
            PersonAssignmentResolver.memberIDs(title: "Adrian Allergiespritze", notes: "",
                                               sourceID: "mama-list", sourceTitle: "Mama",
                                               members: members, sourceAssignments: [:],
                                               automaticMatching: true),
            ["adrian", "mama"]
        )
        XCTAssertEqual(
            PersonAssignmentResolver.memberIDs(title: "Keno Schwimmen", notes: "",
                                               sourceID: "mama-list", sourceTitle: "Mama",
                                               members: members, sourceAssignments: ["mama-list": ["papa"]],
                                               automaticMatching: true),
            ["keno", "papa"]
        )
    }

    func testReminderAssigneeNamesResolveBeforeSharedListFallback() {
        var members = FamilyMember.defaults
        members[4].aliases.append("Katja")
        XCTAssertEqual(
            PersonAssignmentResolver.memberIDs(title: "Sportsachen", notes: "",
                                               sourceID: "shared", sourceTitle: "Boobärs To Do",
                                               members: members, sourceAssignments: [:],
                                               automaticMatching: false, assigneeNames: ["Katja"]),
            ["mama"]
        )
    }

    func testCurrentUserReminderAssignmentMatchesMirAlias() {
        XCTAssertEqual(
            PersonAssignmentResolver.memberIDs(title: "Sportsachen", notes: "",
                                               sourceID: "shared", sourceTitle: "Boobärs To Do",
                                               members: FamilyMember.defaults, sourceAssignments: [:],
                                               automaticMatching: false, assigneeNames: ["Steve Lohr"],
                                               isAssignedToCurrentUser: true),
            ["papa"]
        )
    }

    func testExplicitReminderAssigneeTakesPrecedenceOverCurrentUserFallback() {
        var members = FamilyMember.defaults
        members[4].aliases.append("Katja")
        XCTAssertEqual(
            PersonAssignmentResolver.memberIDs(title: "Achterbahn einpacken", notes: "",
                                               sourceID: "shared", sourceTitle: "Boobärs To Do",
                                               members: members, sourceAssignments: [:],
                                               automaticMatching: false, assigneeNames: ["Katja"],
                                               isAssignedToCurrentUser: true),
            ["mama"]
        )
    }

    func testUnassignedSharedListReminderFallsBackToAll() {
        XCTAssertEqual(
            PersonAssignmentResolver.memberIDs(title: "Sportsachen", notes: "",
                                               sourceID: "shared", sourceTitle: "Boobärs To Do",
                                               members: FamilyMember.defaults, sourceAssignments: [:],
                                               automaticMatching: false),
            ["all"]
        )
    }

    func testReminderHashtagsParticipateInAutomaticPersonMatching() {
        XCTAssertEqual(
            PersonAssignmentResolver.memberIDs(title: "Sportsachen", notes: "",
                                               sourceID: "shared", sourceTitle: "Boobärs To Do",
                                               members: FamilyMember.defaults, sourceAssignments: [:],
                                               automaticMatching: true, hashtags: ["Mama"]),
            ["mama"]
        )
    }

    func testReminderMetadataBridgeHandlesUnsavedReminder() {
        let metadata = FamicalReminderMetadataBridge().metadata(for: EKReminder(eventStore: EKEventStore()))
        XCTAssertTrue(metadata.assigneeNames.isEmpty)
        XCTAssertFalse(metadata.isAssignedToCurrentUser)
        XCTAssertTrue(metadata.hashtags.isEmpty)
    }

    func testPastStateForTimedAllDayBirthdayAndReminderItems() throws {
        let calendar = Calendar.famical
        func at(_ hour: Int, _ minute: Int = 0, day: Int = 6) throws -> Date {
            try XCTUnwrap(calendar.date(from: DateComponents(year: 2025, month: 12, day: day, hour: hour, minute: minute)))
        }
        let now = try at(12)
        func item(_ id: String, start: Date, end: Date, allDay: Bool = false, reminder: Bool = false, title: String = "Termin") -> FamicalItem {
            FamicalItem(id: id, title: title, notes: "", start: start, end: end, allDay: allDay, memberIDs: ["all"], isReminder: reminder)
        }
        XCTAssertTrue(item("past", start: try at(9), end: try at(10)).isPast(at: now))
        XCTAssertFalse(item("ongoing", start: try at(11), end: try at(13)).isPast(at: now))
        XCTAssertFalse(item("upcoming", start: try at(13), end: try at(14)).isPast(at: now))
        XCTAssertFalse(item("all-day", start: try at(0), end: try at(0, day: 7), allDay: true).isPast(at: now))
        XCTAssertFalse(item("birthday", start: try at(0), end: try at(0, day: 7), allDay: true, title: "Geburtstag").isPast(at: now))
        XCTAssertFalse(item("reminder", start: try at(8), end: try at(8), reminder: true).isPast(at: now))
        XCTAssertTrue(item("invalid-duration-past", start: try at(11), end: try at(10)).isPast(at: now))
        XCTAssertFalse(item("invalid-duration-future", start: try at(13), end: try at(12)).isPast(at: now))
    }

    func testNowDividerInsertionIndexAfterPastEvents() throws {
        let calendar = Calendar.famical
        let now = try XCTUnwrap(calendar.date(from: DateComponents(year: 2025, month: 12, day: 6, hour: 12)))
        func event(_ id: String, startHour: Int, endHour: Int) throws -> FamicalItem {
            let start = try XCTUnwrap(calendar.date(from: DateComponents(year: 2025, month: 12, day: 6, hour: startHour)))
            let end = try XCTUnwrap(calendar.date(from: DateComponents(year: 2025, month: 12, day: 6, hour: endHour)))
            return FamicalItem(id: id, title: id, notes: "", start: start, end: end, allDay: false, memberIDs: ["all"], isReminder: false)
        }
        let past = try event("past", startHour: 8, endHour: 9)
        let ongoing = try event("ongoing", startHour: 11, endHour: 13)
        let upcoming = try event("upcoming", startHour: 14, endHour: 15)
        XCTAssertEqual(NowDivider.insertionIndex(in: [past, ongoing, upcoming], at: now), 1)
        XCTAssertEqual(NowDivider.insertionIndex(in: [ongoing, upcoming], at: now), 0)
        XCTAssertEqual(NowDivider.insertionIndex(in: [past], at: now), 1)
        XCTAssertEqual(NowDivider.insertionIndex(in: [], at: now), 0)
    }
}
