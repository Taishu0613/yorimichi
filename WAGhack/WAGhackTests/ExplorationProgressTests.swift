import Testing
import Foundation
import SwiftData
@testable import WAGhack

struct ExplorationProgressTests {
    private let calculator = ExplorationProgressCalculator()

    @Test func 空のマスタでもゼロ除算しない() {
        let summary = calculator.summarize(municipalities: [], visitedCodes: ["13101"])
        #expect(summary.progress.fraction == 0)
        #expect(summary.progress.total == 0)
        #expect(summary.visitedPrefectureCount == 0)
    }

    @Test func 政令市の親と都道府県を除外して特別区は残す() {
        let summary = calculator.summarize(municipalities: [
            entry("01000", "", isPrefecture: true),
            entry("01100", "札幌市"),
            entry("01101", "札幌市中央区"),
            entry("01102", "札幌市北区"),
            entry("13101", "千代田区")
        ], visitedCodes: ["01000", "01100", "01101", "13101", "unknown"])
        #expect(summary.progress.total == 3)
        #expect(summary.progress.visited == 2)
        #expect(summary.visitedPrefectureCount == 2)
        #expect(!summary.eligibleCodes.contains("01100"))
    }

    @Test func 全国は都道府県の率の平均ではなく市区町村の合計で計算する() {
        let summary = calculator.summarize(municipalities: [
            entry("13101", "千代田区"), entry("14101", "横浜市鶴見区"),
            entry("14102", "横浜市神奈川区"), entry("14103", "横浜市西区")
        ], visitedCodes: ["13101"])
        #expect(summary.progress.fraction == 0.25)
        #expect(summary.prefectures.map(\.code) == ["13", "14"])
        #expect(summary.prefectures.last?.progress.visited == 0)
    }

    @Test func 同じコードの重複マスタは一度だけ数える() {
        let municipality = entry("13101", "千代田区")
        let summary = calculator.summarize(municipalities: [municipality, municipality], visitedCodes: ["13101"])
        #expect(summary.progress.total == 1)
        #expect(summary.progress.fraction == 1)
    }

    @Test func 次の目標は切り上げて節目到達後は次へ進む() {
        #expect(ExplorationCount(visited: 1, total: 10).nextGoalText(unit: "市区町村") == "あと2市区町村で25%達成")
        #expect(ExplorationCount(visited: 3, total: 10).nextGoalText(unit: "市区町村") == "あと2市区町村で50%達成")
        #expect(ExplorationCount(visited: 10, total: 10).achievementText == "完全踏破")
        #expect(ExplorationCount(visited: 0, total: 10).achievementText == "旅のはじまり")
        #expect(ExplorationCount(visited: 1, total: 1).nextGoalText(unit: "市区町村") == "すべての市区町村を訪れました！")
        #expect(ExplorationCount(visited: 1, total: 10).nextGoalText(unit: "都道府県") == "あと2都道府県で25%達成")
    }

    @Test func 再集計で削除を反映し訪問済み一覧から外れる() throws {
        let municipalities = [entry("13101", "千代田区"), entry("13102", "中央区")]
        let before = calculator.summarize(municipalities: municipalities, visitedCodes: ["13101"])
        let prefecture = try #require(before.prefectures.first)
        #expect(prefecture.visitedMunicipalities.map(\.code) == ["13101"])
        let after = calculator.summarize(municipalities: municipalities, visitedCodes: [])
        #expect(after.progress.visited == 0)
        #expect(try #require(after.prefectures.first).visitedMunicipalities.isEmpty)
    }

    @Test func 都道府県単独の記録は市区町村を訪れていなくても訪問済み扱いになる() {
        let summary = calculator.summarize(
            municipalities: [entry("13101", "千代田区"), entry("14101", "横浜市鶴見区")],
            visitedCodes: [],
            explicitlyVisitedPrefectureCodes: ["14"]
        )
        let kanagawa = summary.prefectures.first { $0.code == "14" }
        #expect(summary.visitedPrefectures.map(\.code) == ["14"])
        // 都道府県単独の記録があっても、市区町村の進捗(0件)には影響しない。両者は独立している。
        #expect(kanagawa?.progress.visited == 0)
        #expect(kanagawa?.visitedMunicipalities.isEmpty == true)
    }

    @Test func 図鑑には1件でも訪問済みの都道府県だけを出す() {
        let summary = calculator.summarize(municipalities: [
            entry("13101", "千代田区"), entry("14101", "横浜市鶴見区")
        ], visitedCodes: ["13101"])
        #expect(summary.visitedPrefectures.map(\.code) == ["13"])
        #expect(summary.prefectureProgress.visited == 1)
        #expect(summary.prefectureProgress.total == 2)
    }

    @MainActor
    @Test func SwiftDataの訪問削除で対象だけを消して進捗を更新する() throws {
        let container = try ModelContainer(
            for: Municipality.self, SavedPlace.self,
            configurations: ModelConfiguration(isStoredInMemoryOnly: true)
        )
        let context = container.mainContext
        let municipality = Municipality(
            code: "13101", prefectureName: "東京都", municipalityName: "千代田区",
            prefectureKana: "", municipalityKana: "", isPrefecture: false,
            prefectureCode: "13", historyTrivia: "", famousThingsTrivia: ""
        )
        context.insert(municipality)
        let visit = SavedPlace(address: "東京都千代田区", latitude: 0, longitude: 0, municipality: municipality)
        let unknown = SavedPlace(address: "旧記録", latitude: 0, longitude: 0)
        context.insert(visit)
        context.insert(unknown)
        try context.save()
        let store = SavedPlacesStore()
        let before = store.summary(municipalities: [municipality], savedPlaces: [visit, unknown])
        #expect(before.progress.visited == 1)
        #expect(store.excludedPlaces([visit, unknown], summary: before).count == 1)
        store.delete([visit], from: context)
        #expect(store.deletionErrorMessage == nil)
        let remaining = try context.fetch(FetchDescriptor<SavedPlace>())
        #expect(remaining.count == 1)
        #expect(remaining.first?.address == "旧記録")
        #expect(store.summary(municipalities: [municipality], savedPlaces: remaining).progress.visited == 0)
    }

    /// 都道府県のページ・東京23区のページは、その県の行だけを読んで集計する(地図から詳細を開くときに固まらないように)。
    @MainActor
    @Test func 県の行だけを読んで集計しても県の制覇率と23区と政令指定都市は全件のときと同じ() throws {
        let container = try ModelContainer(
            for: Municipality.self, SavedPlace.self,
            configurations: ModelConfiguration(isStoredInMemoryOnly: true)
        )
        let context = container.mainContext
        let rows: [(String, String, String, Bool)] = [
            ("13000", "東京都", "", true), ("13101", "東京都", "千代田区", false), ("13113", "東京都", "渋谷区", false),
            ("13201", "東京都", "八王子市", false),
            ("14000", "神奈川県", "", true), ("14100", "神奈川県", "横浜市", false),
            ("14101", "神奈川県", "横浜市鶴見区", false), ("14102", "神奈川県", "横浜市神奈川区", false),
        ]
        var byCode: [String: Municipality] = [:]
        for (code, prefectureName, name, isPrefecture) in rows {
            let municipality = Municipality(
                code: code, prefectureName: prefectureName, municipalityName: name,
                prefectureKana: "", municipalityKana: "", isPrefecture: isPrefecture,
                prefectureCode: String(code.prefix(2)), historyTrivia: "", famousThingsTrivia: "\(name)のみどころ"
            )
            context.insert(municipality)
            byCode[code] = municipality
        }
        let visits = ["13113", "13201", "14101"].map { code in
            SavedPlace(address: code, latitude: 0, longitude: 0, municipality: byCode[code])
        }
        visits.forEach(context.insert)
        try context.save()

        let all = try context.fetch(Municipality.summaryDescriptor(adding: [\.famousThingsTrivia]))
        for prefectureCode in ["13", "14"] {
            let scoped = try context.fetch(
                Municipality.summaryDescriptor(prefectureCode: prefectureCode, adding: [\.famousThingsTrivia])
            )
            #expect(scoped.allSatisfy { $0.prefectureCode == prefectureCode })
            #expect(scoped.count == all.filter { $0.prefectureCode == prefectureCode }.count)

            let full = try #require(SavedPlacesStore().summary(municipalities: all, savedPlaces: visits)
                .prefectures.first { $0.code == prefectureCode })
            let partial = try #require(SavedPlacesStore().summary(municipalities: scoped, savedPlaces: visits)
                .prefectures.first { $0.code == prefectureCode })
            #expect(partial.progress.visited == full.progress.visited)
            #expect(partial.progress.total == full.progress.total)
            #expect(partial.visitedCodes == full.visitedCodes)
            #expect(partial.municipalities.map(\.code) == full.municipalities.map(\.code))
            #expect(partial.designatedCities.map(\.code) == full.designatedCities.map(\.code))
            #expect(partial.designatedCities.map(\.visitedWardCodes) == full.designatedCities.map(\.visitedWardCodes))
            #expect(partial.tokyoSpecialWards?.visitedWardCodes == full.tokyoSpecialWards?.visitedWardCodes)
            #expect(partial.tokyoSpecialWards?.wards.map(\.code) == full.tokyoSpecialWards?.wards.map(\.code))
        }
    }

    @Test func 区を1つ訪れると政令指定都市も訪問済みになり全区で制覇() throws {
        let municipalities = [
            entry("23100", "名古屋市"), entry("23101", "名古屋市千種区"), entry("23102", "名古屋市東区"),
            entry("23201", "豊橋市"), entry("13101", "千代田区")
        ]
        let started = calculator.summarize(municipalities: municipalities, visitedCodes: ["23101", "13101"])
        let city = try #require(started.designatedCities.first)
        #expect(started.designatedCities.count == 1)
        #expect(city.name == "名古屋市")
        #expect(city.wards.map(\.code) == ["23101", "23102"])
        #expect(city.isVisited && !city.isComplete)
        #expect(started.designatedCityProgress.visited == 1)
        // 市の訪問は区の踏破率に影響しない。
        #expect(started.progress.total == 4)

        let complete = calculator.summarize(municipalities: municipalities, visitedCodes: ["23101", "23102"])
        #expect(complete.designatedCities.first?.isComplete == true)
        // 区を特定できず市のコードで記録された訪問でも、市は訪問済みになる。
        let cityOnly = calculator.summarize(municipalities: municipalities, visitedCodes: ["23100"])
        #expect(cityOnly.designatedCities.first?.isVisited == true)
        #expect(cityOnly.designatedCities.first?.progress.visited == 0)
    }

    @Test func 東京23区を区の一覧と進み具合として組み立て市部は含めない() {
        let summary = calculator.summarize(municipalities: [
            entry("13101", "千代田区"), entry("13113", "渋谷区"), entry("13201", "八王子市")
        ], visitedCodes: ["13113", "13201"])
        let wards = try? #require(summary.tokyoSpecialWards)
        #expect(wards?.code == TokyoSpecialWards.key)
        #expect(wards?.wards.map(\.code) == ["13101", "13113"])
        #expect(wards?.progress.visited == 1)
        #expect(wards?.isVisited == true)
    }

    @Test func 東京都のページでは訪れた23区の区を多摩の市と分ける() {
        let summary = calculator.summarize(municipalities: [
            entry("13101", "千代田区"), entry("13113", "渋谷区"), entry("13201", "八王子市"), entry("14100", "横浜市")
        ], visitedCodes: ["13113", "13201", "14100"])
        let tokyo = summary.prefectures.first { $0.code == "13" }
        #expect(tokyo?.tokyoSpecialWards?.progress.visited == 1)
        #expect(tokyo?.visitedMunicipalitiesOutsideTokyoSpecialWards.map(\.code) == ["13201"])
        // 東京都以外には23区の分類が無く、訪れた市区町村はそのまま並ぶ。
        let kanagawa = summary.prefectures.first { $0.code == "14" }
        #expect(kanagawa?.tokyoSpecialWards == nil)
        #expect(kanagawa?.visitedMunicipalitiesOutsideTokyoSpecialWards.map(\.code) == ["14100"])
    }

    private func entry(_ code: String, _ name: String, isPrefecture: Bool = false) -> ExplorationMunicipality {
        ExplorationMunicipality(
            code: code, name: name, prefectureCode: String(code.prefix(2)),
            prefectureName: String(code.prefix(2)), isPrefecture: isPrefecture
        )
    }
}
