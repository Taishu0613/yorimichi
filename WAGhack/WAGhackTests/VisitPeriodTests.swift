import Foundation
import Testing
@testable import WAGhack

@MainActor
struct VisitPeriodTests {
    @Test func 先月は閏年の二月を含み今月の開始で終わる() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try #require(TimeZone(identifier: "Asia/Tokyo"))
        let date = try #require(calendar.date(from: DateComponents(year: 2024, month: 3, day: 31)))
        let result = try VisitPeriod.lastMonth.interval(containing: date, calendar: calendar)
        #expect(result.duration == 29 * 86400)
        #expect(calendar.component(.month, from: result.start) == 2)
        #expect(calendar.component(.day, from: result.end) == 1)
    }

    @Test func 年越しでも前の期間と現在の期間は連続する() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.firstWeekday = 2
        let date = try #require(calendar.date(from: DateComponents(year: 2024, month: 1, day: 1)))
        let pairs: [(VisitPeriod, VisitPeriod)] = [
            (.yesterday, .today), (.lastWeek, .thisWeek), (.lastMonth, .thisMonth), (.lastYear, .thisYear)
        ]
        for (before, after) in pairs {
            #expect(try before.interval(containing: date, calendar: calendar).end == date)
            #expect(try after.interval(containing: date, calendar: calendar).start == date)
        }
    }

    @Test func 省略は四件から() {
        #expect(VisitListPreview.text(["甲", "乙", "丙"]) == "甲、乙、丙")
        #expect(VisitListPreview.text(["甲", "乙", "丙", "丁"]) == "甲、乙、丙など")
    }
}
