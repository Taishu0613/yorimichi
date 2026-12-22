import ActivityKit
import Foundation
import SwiftData
import Testing
@testable import WAGhack

@MainActor
struct TravelModeTests {
    @Test func 最初と街が変わったときはすぐ更新し同じ街だけ間隔を空ける() {
        #expect(TravelModeStore.shouldUpdate(code: "13101", previous: nil, elapsed: 0))
        #expect(TravelModeStore.shouldUpdate(code: "13104", previous: "13101", elapsed: 1))
        #expect(TravelModeStore.shouldUpdate(code: "14101", previous: "13104", elapsed: 1))
        #expect(!TravelModeStore.shouldUpdate(code: "14101", previous: "14101", elapsed: 119))
        #expect(TravelModeStore.shouldUpdate(code: "14101", previous: "14101", elapsed: 120))
    }

    @Test func 更新待ちは継続し外部終了や削除では停止する() {
        #expect(TravelModeStore.isOngoing(.active))
        #expect(TravelModeStore.isOngoing(.stale))
        #expect(!TravelModeStore.isOngoing(.ended))
        #expect(!TravelModeStore.isOngoing(.dismissed))
    }

    @Test func 県境を越えても訪問保存せずマスタから表示名と形のコードを取得する() throws {
        let container = try ModelContainer(for: Municipality.self, SavedPlace.self,
                                           configurations: ModelConfiguration(isStoredInMemoryOnly: true))
        let context = container.mainContext
        for (code, prefecture, name) in [("13101", "東京都", "千代田区"), ("14101", "神奈川県", "横浜市鶴見区"), ("14000", "神奈川県", "")] {
            context.insert(Municipality(code: code, prefectureName: prefecture, municipalityName: name,
                                        prefectureKana: "", municipalityKana: "", isPrefecture: name.isEmpty,
                                        prefectureCode: String(code.prefix(2)), historyTrivia: "", famousThingsTrivia: ""))
        }
        try context.save()
        let date = Date.now
        let first = try TravelModeStore.resolve(code: "13101", at: date, in: context)
        let next = try TravelModeStore.resolve(code: "14101", at: date, in: context)
        #expect(first?.prefectureCode == "13")
        #expect(next?.prefectureCode == "14")
        #expect(next?.municipality == "横浜市鶴見区")
        #expect(next?.guide?.isRecorded == false)
        #expect(next?.updatedAt == date)
        #expect(try TravelModeStore.resolve(code: "14000", at: date, in: context) == nil)
        #expect(try TravelModeStore.resolve(code: "99999", at: date, in: context) == nil)
        #expect(try context.fetchCount(FetchDescriptor<SavedPlace>()) == 0)
    }

    @Test func 保存と削除を反映し同じ街の都市伝説だけ維持する() throws {
        let container = try ModelContainer(for: Municipality.self, SavedPlace.self,
                                           configurations: ModelConfiguration(isStoredInMemoryOnly: true))
        let area = Municipality(code: "14103", prefectureName: "神奈川県", municipalityName: "横浜市西区",
                                prefectureKana: "", municipalityKana: "", isPrefecture: false, prefectureCode: "14",
                                historyTrivia: "ある神社の話。続き。", famousThingsTrivia: "港の街。続き。",
                                spotsJSON: #"[{"name":"日本丸","category":"history","action":"帆船を見学"}]"#)
        let context = container.mainContext
        context.insert(area)
        try context.save()
        let date = Date.now
        func current() throws -> TravelAttributes.ContentState {
            let result = try TravelModeStore.resolve(code: "14103", at: date, in: ModelContext(container))
            return try #require(result)
        }
        var first = try current()
        // 「この街でできること」にスポットがあっても、図鑑の読み物を表示する。
        #expect(first.guide?.highlight == "港の街。")
        #expect(first.guide?.reading == "港の街。")
        #expect(first.guide?.legend == "ある神社の話。")
        let differentTown = first.toggleLegend(for: "14102")
        #expect(!differentTown)
        let opened = first.toggleLegend(for: "14103")
        #expect(opened)
        #expect(first.guide?.reading == "ある神社の話。")
        let saved = SavedPlace(address: "", latitude: 0, longitude: 0, municipality: area)
        context.insert(saved)
        try context.save()
        var updated = try current()
        updated.keepSelection(from: first)
        #expect(first.guide?.progress == 0)
        #expect(updated.guide?.progress == 1)
        #expect(updated.guide?.isRecorded == true)
        #expect(updated.guide?.showsLegend == true)
        #expect(updated.guide?.percentage != first.guide?.percentage)
        #expect(updated.updatedAt == date)
        let closed = updated.toggleLegend(for: "14103")
        #expect(closed)
        #expect(updated.guide?.reading == "港の街。")
        #expect(updated.guide?.showsLegend == false)
        context.delete(saved)
        area.historyTrivia = "横浜市西区には、特に有名な怪談・都市伝説はありません。"
        area.spotsJSON = ""
        try context.save()
        var removed = try current()
        removed.keepSelection(from: first)
        #expect(removed.guide?.isRecorded == false)
        #expect(removed.guide?.highlight == "港の街。")
        #expect(removed.guide?.legend == nil)
        let unavailable = removed.toggleLegend(for: "14103")
        #expect(!unavailable)
        #expect(removed.guide?.reading == "港の街。")
    }

    @Test func 測位中や街の切替途中は別の街の記録操作を許可しない() {
        var place = TravelAttributes.ContentState(prefectureCode: "14", prefecture: "神奈川県", municipality: "横浜市西区", updatedAt: .now)
        #expect(!place.matchesTown(nil))
        #expect(!place.matchesTown("14103"))
        #expect(place.confirmedPrefecture == nil)
        place.guide = .init(code: "14103", isRecorded: true, percentage: "1%", highlight: "港", legend: nil)
        #expect(!place.matchesTown(nil))
        #expect(!place.matchesTown("14104"))
        #expect(place.matchesTown("14103"))
        #expect(place.confirmedPrefecture == "14")
    }

    @Test func 旧旅行の読み物は数値がなくても復元し別の街からの操作を無視する() throws {
        let old = #"{"prefectureCode":"13","prefecture":"東京都","municipality":"港区","updatedAt":0,"guide":{"code":"13103","isRecorded":true,"percentage":"1%","highlight":"港","legend":"話","showsLegend":true}}"#
        var place = try JSONDecoder().decode(TravelAttributes.ContentState.self, from: Data(old.utf8))
        #expect(place.guide?.progress == nil)
        let changed = place.toggleLegend(for: "14103")
        #expect(!changed)
        #expect(place.guide?.reading == "話")
    }

    @Test func 別の街には選択を引き継がず旧版の表示も復元できる() throws {
        let old = #"{"prefectureCode":"13","prefecture":"東京都","municipality":"港区","updatedAt":0}"#
        var previous = try JSONDecoder().decode(TravelAttributes.ContentState.self, from: Data(old.utf8))
        #expect(previous.guide == nil)
        previous.guide = .init(code: "13103", isRecorded: false, percentage: "0%", highlight: "港", legend: "話", showsLegend: true)
        var next = TravelAttributes.ContentState(prefectureCode: "14", prefecture: "神奈川県",
                                                 municipality: "横浜市西区", updatedAt: .now)
        next.guide = .init(code: "14103", isRecorded: true, percentage: "2%", highlight: "帆船", legend: "伝説")
        next.keepSelection(from: previous)
        #expect(next.guide?.showsLegend == false)
        #expect(try JSONEncoder().encode(next).count < 4096)
    }
}
