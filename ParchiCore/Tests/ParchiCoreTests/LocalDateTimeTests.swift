import Foundation
import Testing
@testable import ParchiCore

@Suite struct LocalDateTimeTests {
    @Test func parsesDayOnly() throws {
        let parsed = try #require(LocalDateTime.parse("2026-12-15", in: london))
        #expect(parsed.hasTime == false)
        #expect(LocalDateTime.format(parsed.date, hasTime: true, in: london) == "2026-12-15T00:00")
    }

    @Test func parsesDateAndTime() throws {
        let parsed = try #require(LocalDateTime.parse("2026-12-15T18:30", in: london))
        #expect(parsed.hasTime)
        #expect(LocalDateTime.format(parsed.date, hasTime: true, in: london) == "2026-12-15T18:30")
    }

    @Test func acceptsSecondsAndASpaceSeparator() {
        #expect(LocalDateTime.parse("2026-12-15T18:30:15", in: london)?.hasTime == true)
        #expect(LocalDateTime.parse("2026-12-15 18:30", in: london)?.hasTime == true)
    }

    @Test(arguments: ["", "tomorrow", "2026-02-30", "2026-13-01", "26-12-01", "2026-12-15T24:00", "2026-12-15T18:60", "2026-12-15T18", "2026-12-15T18:30Z"])
    func rejectsInvalid(_ text: String) {
        #expect(LocalDateTime.parse(text, in: london) == nil)
    }

    @Test func resolvesInTheGivenTimeZone() throws {
        let tokyo = TimeZone(identifier: "Asia/Tokyo")!
        let inLondon = try #require(LocalDateTime.parse("2026-12-15T09:00", in: london)).date
        let inTokyo = try #require(LocalDateTime.parse("2026-12-15T09:00", in: tokyo)).date
        #expect(inLondon.timeIntervalSince(inTokyo) == 9 * 3600)
    }

    @Test func usesSummerTime() throws {
        // London is UTC+1 in July, so 09:00 local is 08:00 UTC.
        let date = try #require(LocalDateTime.parse("2026-07-01T09:00", in: london)).date
        #expect(LocalDateTime.format(date, hasTime: true, in: TimeZone(identifier: "UTC")!) == "2026-07-01T08:00")
    }

    @Test func keepsATimeSkippedBySpringForward() throws {
        // Clocks jump from 01:00 to 02:00 in London on 28 March 2027.
        let date = try #require(LocalDateTime.parse("2027-03-28T01:30", in: london)).date
        #expect(LocalDateTime.format(date, hasTime: true, in: london) == "2027-03-28T02:30")
    }

    @Test func describesNowWithWeekdayAndZone() {
        let text = LocalDateTime.describeNow(at("2026-12-03T10:15"), in: london)
        #expect(text == "Current local time: Thursday 2026-12-03T10:15, time zone Europe/London.")
    }
}
