import Foundation
import SwiftData
import Testing
@testable import WAGhack

@MainActor
struct VisitQueryTests {
    @Test func 県内の未訪問だけを親市を除いてコード順に返す() throws {
        let container = try makeContainer()
        let context = container.mainContext
        let saved = municipality("23102", "名古屋市東区")
        context.insert(municipality("23103", "名古屋市北区"))
        context.insert(municipality("23100", "名古屋市"))
        context.insert(municipality("23101", "名古屋市千種区"))
        context.insert(municipality("13101", "千代田区", prefecture: "東京都"))
        context.insert(saved)
        context.insert(visit(saved, at: 10))
        try context.save()

        let names = try VisitQuery.unvisited(in: "23", from: container)
        #expect(names == ["名古屋市千種区", "名古屋市北区"])
        #expect(throws: VisitQuery.Failure.notReady) {
            try VisitQuery.unvisited(in: "01", from: container)
        }
    }

    @Test func 最新保存が開始以上終了未満の街だけを県名付きで新しい順に返す() throws {
        let container = try makeContainer()
        let context = container.mainContext
        let first = municipality("23101", "名古屋市千種区")
        let last = municipality("13101", "千代田区", prefecture: "東京都")
        let changed = municipality("23102", "名古屋市東区")
        let city = municipality("23100", "名古屋市")
        for item in [first, last, changed, city] {
            context.insert(item)
        }
        context.insert(visit(first, at: 10))
        context.insert(visit(last, at: 19))
        context.insert(visit(last, at: 11))
        context.insert(visit(changed, at: 12))
        context.insert(visit(changed, at: 20))
        context.insert(visit(city, at: 15))
        try context.save()

        let interval = DateInterval(start: Date(timeIntervalSince1970: 10), duration: 10)
        let names = try VisitQuery.recorded(in: interval, from: container)
        #expect(names == ["東京都千代田区", "愛知県名古屋市千種区"])
    }

    @Test func 県内すべて記録済みなら空一覧を返す() throws {
        let container = try makeContainer()
        let item = municipality("23201", "豊橋市")
        container.mainContext.insert(item)
        container.mainContext.insert(visit(item, at: 20))
        try container.mainContext.save()
        #expect(try VisitQuery.unvisited(in: "23", from: container).isEmpty)
    }

    @Test func 北海道の二つの泊村を記録済みと未記録で区別する() throws {
        let container = try makeContainer()
        let village = municipality("01403", "泊村", prefecture: "北海道")
        container.mainContext.insert(village)
        container.mainContext.insert(municipality("01696", "泊村", prefecture: "北海道"))
        container.mainContext.insert(visit(village, at: 10))
        try container.mainContext.save()
        let interval = DateInterval(start: Date(timeIntervalSince1970: 0), duration: 20)
        #expect(try VisitQuery.unvisited(in: "01", from: container) == ["国後郡泊村"])
        #expect(try VisitQuery.recorded(in: interval, from: container) == ["北海道古宇郡泊村"])
    }

    @Test func 音声案内は図鑑の各本文を省略せず記録を増やさない() throws {
        let container = try makeContainer()
        let town = municipality("23102", "名古屋市東区")
        town.famousThingsTrivia = "名所です。続きも読みます。"
        town.historyTrivia = " 地元で伝わる話です。 "
        container.mainContext.insert(town)
        try container.mainContext.save()
        #expect(try VoiceTopic.town.answer(code: "23102", in: container) == "愛知県名古屋市東区")
        #expect(try VoiceTopic.highlight.answer(code: "23102", in: container) == "愛知県名古屋市東区です。名所です。続きも読みます。")
        #expect(try VoiceTopic.legend.answer(code: "23102", in: container) == "愛知県名古屋市東区です。地元で伝わる話です。")
        #expect(throws: VisitQuery.Failure.notReady) { try VoiceTopic.town.answer(code: "00000", in: container) }
        #expect(try VisitQuery.read(from: container) == 0)
    }

    @Test func 踏破率は政令市の親と他県を除き再記録をまとめる() throws {
        let container = try makeContainer()
        let context = container.mainContext
        let town = municipality("23102", "名古屋市東区")
        context.insert(town)
        context.insert(municipality("23100", "名古屋市"))
        context.insert(municipality("23101", "名古屋市千種区"))
        context.insert(municipality("13101", "千代田区", prefecture: "東京都"))
        context.insert(visit(town, at: 10))
        context.insert(visit(town, at: 20))
        try context.save()
        let area = try VisitQuery.progress(in: "23", from: container)
        #expect(area.progress.total == 2)
        #expect(area.progress.fraction == 0.5)
        #expect(try VoiceTopic.legend.answer(code: "23102", in: container).hasSuffix("特に有名な話はありません。"))
    }

    private func makeContainer() throws -> ModelContainer {
        try ModelContainer(
            for: Municipality.self, SavedPlace.self,
            configurations: ModelConfiguration(isStoredInMemoryOnly: true)
        )
    }

    private func municipality(_ code: String, _ name: String, prefecture: String = "愛知県") -> Municipality {
        Municipality(
            code: code, prefectureName: prefecture, municipalityName: name,
            prefectureKana: "", municipalityKana: "", isPrefecture: false,
            prefectureCode: String(code.prefix(2)), historyTrivia: "", famousThingsTrivia: ""
        )
    }

    private func visit(_ municipality: Municipality, at seconds: TimeInterval) -> SavedPlace {
        SavedPlace(
            address: "", latitude: 0, longitude: 0,
            savedAt: Date(timeIntervalSince1970: seconds), municipality: municipality
        )
    }
}
