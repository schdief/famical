import XCTest
@testable import Famical

final class FamicalTests: XCTestCase {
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
    }

    func testDateWindowsUseRollingRangesAndMondayWeekStart() throws {
        let calendar = Calendar.famical
        let formatter = ISO8601DateFormatter()
        formatter.timeZone = calendar.timeZone
        let date = try XCTUnwrap(formatter.date(from: "2025-02-05T12:00:00+01:00"))
        let seven = CalendarRange.sevenDays.dates(around: date, calendar: calendar)
        XCTAssertEqual(seven.count, 7)
        XCTAssertEqual(calendar.component(.day, from: seven[0]), 5)
        XCTAssertEqual(CalendarRange.threeDays.dates(around: date, calendar: calendar).count, 3)
        let week = CalendarRange.week.dates(around: date, calendar: calendar)
        XCTAssertEqual(week.count, 7)
        XCTAssertEqual(calendar.component(.weekday, from: week[0]), 2)
        XCTAssertEqual(calendar.component(.day, from: week[0]), 3)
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

    func testOlderPreferencesDefaultUndatedReminderSettingToFalse() throws {
        let current = try XCTUnwrap(try JSONSerialization.jsonObject(with: JSONEncoder().encode(AppPreferences())) as? [String: Any])
        var older = current
        older.removeValue(forKey: "showUndatedReminders")
        let decoded = try JSONDecoder().decode(AppPreferences.self, from: JSONSerialization.data(withJSONObject: older))
        XCTAssertFalse(decoded.showUndatedReminders)
    }
}
