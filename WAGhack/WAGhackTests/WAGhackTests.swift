//
//  WAGhackTests.swift
//  WAGhackTests
//
//  Created by 若杉泰周 on 2026/08/23.
//

import Testing
import CoreLocation
import Foundation
import SwiftData
@testable import WAGhack

struct WAGhackTests {
    @Test func 住所変換では端末の現在ロケールを使用する() {
        #expect(AddressResolver.preferredLocale.identifier == Locale.current.identifier)
    }

    @Test func savedPlaceが住所と座標を保持する() {
        let place = SavedPlace(
            address: "東京都千代田区千代田1-1",
            latitude: 35.685175,
            longitude: 139.752800
        )

        #expect(place.address == "東京都千代田区千代田1-1")
        #expect(place.coordinate.latitude == 35.685175)
        #expect(place.coordinate.longitude == 139.752800)
    }

    @MainActor
    @Test func CSVマスタを空欄とヘッダー内改行を含めて読み込める() throws {
        let url = try #require(
            Bundle.main.url(
                forResource: MunicipalityMasterImporter.resourceName,
                withExtension: "csv"
            )
        )
        let source = try String(contentsOf: url, encoding: .utf8)

        let records = try MunicipalityMasterImporter().records(from: source)

        #expect(records.count == 1_965)
        let hokkaido = try #require(records.first(where: { $0.code == "01000" }))
        #expect(hokkaido.isPrefecture)
        #expect(hokkaido.municipalityName.isEmpty)
        #expect(hokkaido.historyTrivia.isEmpty)
        #expect(hokkaido.famousThingsTrivia.isEmpty)
        #expect(hokkaido.spotsJSON.isEmpty)
    }

    @MainActor
    @Test func 同じCSVから指紋と同期データを作れる() async throws {
        let source = try await MunicipalityMasterSource.read()
        #expect(source.fingerprint == MunicipalityMasterSyncGate.fingerprint(of: source.data))
        let container = try ModelContainer(for: Municipality.self, SavedPlace.self,
            configurations: ModelConfiguration(isStoredInMemoryOnly: true))
        try await MunicipalityMasterStore.importMaster(source, into: container)
        let count = try ModelContext(container).fetchCount(FetchDescriptor<Municipality>())
        #expect(count == 1_965)
    }

    @Test func CSVの破損や途中欠落を同期前に拒否する() throws {
        let importer = MunicipalityMasterImporter()
        let data = try MunicipalityMasterImporter.sourceData()
        let text = try #require(String(data: data, encoding: .utf8))
        let firstRow = try #require(text.range(of: "\"01000\""))
        let header = String(text[..<firstRow.lowerBound])
        let prefecture = "\"01000\",北海道,,ﾎｯｶｲﾄﾞｳ,,TRUE,01,,,\n"
        let city = "01100,北海道,札幌市,ﾎｯｶｲﾄﾞｳ,ｻｯﾎﾟﾛｼ,FALSE,01,,,\n"
        #expect(throws: MunicipalityMasterImportError.invalidEncoding) {
            try importer.records(from: Data([0xFF]))
        }
        #expect(throws: MunicipalityMasterImportError.invalidHeader) {
            try importer.records(from: header.replacingOccurrences(of: "行政区域コード", with: "別の列"))
        }
        #expect(throws: MunicipalityMasterImportError.incompleteMaster) {
            try importer.records(from: header + prefecture + city)
        }
        #expect(throws: MunicipalityMasterImportError.duplicateCode("01100")) {
            try importer.records(from: header + prefecture + city + city)
        }
        for invalid in ["A1100", "0110", "02100", "01000"] {
            let row = city.replacingOccurrences(of: "01100", with: invalid)
            #expect(throws: MunicipalityMasterImportError.invalidArea(row: 2)) {
                try importer.records(from: header + row)
            }
        }
    }

    @MainActor
    @Test func 同件数以上の旧コードと保存済みマスタの欠落を区別する() throws {
        let suite = UUID().uuidString
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let gate = MunicipalityMasterSyncGate(userDefaults: defaults)
        gate.markSynchronized(fingerprint: "test")
        #expect(gate.needsSynchronization(fingerprint: "test", storedMunicipalityCount: 1_964))
        #expect(!gate.needsSynchronization(fingerprint: "test", storedMunicipalityCount: 1_966))
    }

    @MainActor
    @Test func 同一コードの重複をまとめても旧コードと両方の訪問記録を維持する() async throws {
        let container = try ModelContainer(for: Municipality.self, SavedPlace.self,
            configurations: ModelConfiguration(isStoredInMemoryOnly: true))
        let context = ModelContext(container)
        for code in ["01101", "01101", "01102", "01103"] {
            let area = makeMunicipality(code: code, prefectureName: "北海道", municipalityName: "旧名")
            context.insert(area)
            if code != "01103" {
                context.insert(SavedPlace(address: code, latitude: 43, longitude: 141, municipality: area))
            }
        }
        try context.save()
        let store = MunicipalityMasterStore(modelContainer: container)
        let current = makeRecord(code: "01101", municipalityName: "札幌市中央区")
        try await store.synchronize(records: [current])
        try await store.synchronize(records: [current])
        let verification = ModelContext(container)
        let areas = try verification.fetch(FetchDescriptor<Municipality>())
        let visits = try verification.fetch(FetchDescriptor<SavedPlace>())
        #expect(areas.map(\.code).sorted() == ["01101", "01102"])
        #expect(visits.count == 3)
        #expect(visits.allSatisfy { $0.municipality?.code == $0.address })
        let canonical = try #require(areas.first { $0.code == "01101" })
        #expect(visits.filter { $0.municipality === canonical }.count == 2)
    }

    @Test func みどころのJSONを順位の順に読み知らない区分はotherにする() {
        let spots = YorimichiSpot.spots(fromJSON: """
        [{"name":"千葉ポートタワー","category":"view","action":"港の景色を眺める","reason":"東京湾を一望できる"},
         {"name":"千葉神社","category":"shrine","action":"","reason":""},
         {"name":"新しい場所","category":"unknown"}]
        """)

        #expect(spots.map(\.rank) == [1, 2, 3])
        #expect(spots[0].displayAction == "港の景色を眺める")
        #expect(spots[1].displayAction == SpotExperience.shrine.actionPhrase)
        #expect(spots[1].reason == nil)
        #expect(spots[2].experience == .other)
        #expect(spots[2].displayAction == nil)
    }

    @Test func みどころが空欄や壊れたJSONなら0件にする() {
        #expect(YorimichiSpot.spots(fromJSON: "").isEmpty)
        #expect(YorimichiSpot.spots(fromJSON: "{壊れている").isEmpty)
    }

    @Test func 市区町村照合では政令指定都市より具体的な区を選ぶ() throws {
        let sapporo = makeMunicipality(
            code: "01100",
            prefectureName: "北海道",
            municipalityName: "札幌市"
        )
        let chuoWard = makeMunicipality(
            code: "01101",
            prefectureName: "北海道",
            municipalityName: "札幌市中央区"
        )

        let matched = MunicipalityMatcher().match(
            japaneseAddress: "〒060-0001 北海道札幌市中央区北一条西2丁目",
            municipalities: [sapporo, chuoWard]
        )

        #expect(matched?.code == "01101")
    }

    @Test func 同名市区町村は行政区域コードの小さい候補を選ぶ() {
        let firstTomari = makeMunicipality(
            code: "01403",
            prefectureName: "北海道",
            municipalityName: "泊村"
        )
        let secondTomari = makeMunicipality(
            code: "01696",
            prefectureName: "北海道",
            municipalityName: "泊村"
        )

        let matched = MunicipalityMatcher().match(
            japaneseAddress: "北海道古宇郡泊村",
            municipalities: [secondTomari, firstTomari]
        )

        #expect(matched?.code == "01403")
    }

    @MainActor
    @Test func 市区町村マスタをSwiftDataへ同期して更新できる() async throws {
        let schema = Schema([Municipality.self, SavedPlace.self])
        let configuration = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true)
        let container = try ModelContainer(for: schema, configurations: [configuration])
        let store = MunicipalityMasterStore(modelContainer: container)

        let initialRecords = [
            makeRecord(code: "01101", municipalityName: "札幌市中央区", historyTrivia: "最初の豆知識"),
            makeRecord(code: "01102", municipalityName: "札幌市北区")
        ]
        try await store.synchronize(records: initialRecords)

        let initialContext = ModelContext(container)
        let initialMunicipalities = try initialContext.fetch(FetchDescriptor<Municipality>())
        #expect(initialMunicipalities.count == 2)

        let updatedRecords = [
            makeRecord(code: "01101", municipalityName: "札幌市中央区", historyTrivia: "更新後の豆知識")
        ]
        try await store.synchronize(records: updatedRecords)

        let updatedContext = ModelContext(container)
        let updatedMunicipalities = try updatedContext.fetch(FetchDescriptor<Municipality>())
        #expect(updatedMunicipalities.count == 1)
        #expect(updatedMunicipalities.first?.code == "01101")
        #expect(updatedMunicipalities.first?.historyTrivia == "更新後の豆知識")
    }

    @Test func 住所が取得できない場合は座標を表示できる文字列にする() {
        let location = CLLocation(latitude: 35.685175, longitude: 139.752800)

        let fallback = AddressResolver.coordinateFallback(for: location)

        #expect(fallback == "現在地（35.68518, 139.75280）")
    }

    private func makeMunicipality(
        code: String,
        prefectureName: String,
        municipalityName: String
    ) -> Municipality {
        Municipality(
            code: code,
            prefectureName: prefectureName,
            municipalityName: municipalityName,
            prefectureKana: "",
            municipalityKana: "",
            isPrefecture: false,
            prefectureCode: String(code.prefix(2)),
            historyTrivia: "",
            famousThingsTrivia: ""
        )
    }

    private func makeRecord(
        code: String,
        municipalityName: String,
        historyTrivia: String = ""
    ) -> MunicipalityMasterRecord {
        MunicipalityMasterRecord(
            code: code,
            prefectureName: "北海道",
            municipalityName: municipalityName,
            prefectureKana: "ﾎｯｶｲﾄﾞｳ",
            municipalityKana: "",
            isPrefecture: false,
            prefectureCode: "01",
            historyTrivia: historyTrivia,
            famousThingsTrivia: "",
            spotsJSON: ""
        )
    }
}
