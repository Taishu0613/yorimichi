import Foundation
import Testing
@testable import WAGhack

@MainActor
struct MunicipalityDetailHistoryTests {
    @Test func 初訪問日があれば日付と回数を出す() {
        let date = Date(timeIntervalSince1970: 1_780_000_000)
        let text = MunicipalityDetailScreen.historyText(firstVisitedAt: date, visitCount: 3)
        #expect(text.hasPrefix("初訪問 "))
        #expect(text.contains(date.formatted(.dateTime.year().month().day())))
        #expect(text.hasSuffix("・訪問 3回"))
    }

    @Test func 回数が無い記録は1回として数える() {
        let text = MunicipalityDetailScreen.historyText(firstVisitedAt: .now, visitCount: nil)
        #expect(text.hasSuffix("・訪問 1回"))
    }

    @Test func 旧版の記録は回数を下限として扱う() {
        #expect(MunicipalityDetailScreen.historyText(firstVisitedAt: nil, visitCount: 2)
            == "訪問 2回以上(初訪問日は以前の記録のため不明)")
    }

    @Test func ピルの回数も旧版の記録では下限にする() {
        #expect(MunicipalityDetailScreen.countText(firstVisitedAt: .now, visitCount: 3) == "3回訪問")
        #expect(MunicipalityDetailScreen.countText(firstVisitedAt: nil, visitCount: 2) == "2回以上訪問")
    }

    @Test func スタンプの日付は端末の暦の年月日にする() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try #require(TimeZone(identifier: "Asia/Tokyo"))
        // 2026-11-02 15:30 UTC は日本では3日。
        #expect(TownVisitStamp.dateText(Date(timeIntervalSince1970: 1_793_633_400), calendar: calendar) == "2026.11.3")
    }
}
