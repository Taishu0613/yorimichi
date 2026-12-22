import Foundation
import SwiftData
import Testing
@testable import WAGhack

@MainActor
struct VisitBackupTests {
    private let timestamp = Date(timeIntervalSince1970: 1_700_000_000)

    private func container(withVisits: Bool = false) throws -> ModelContainer {
        let container = try ModelContainer(for: Municipality.self, SavedPlace.self, VisitedPrefecture.self,
                                           configurations: ModelConfiguration(isStoredInMemoryOnly: true))
        let context = container.mainContext
        let town = Municipality(code: "13101", prefectureName: "東京都", municipalityName: "千代田区",
                                prefectureKana: "", municipalityKana: "", isPrefecture: false,
                                prefectureCode: "13", historyTrivia: "", famousThingsTrivia: "")
        context.insert(town)
        if withVisits {
            context.insert(SavedPlace(address: "千代田区", latitude: 35, longitude: 139, savedAt: timestamp, municipality: town))
            context.insert(VisitedPrefecture(code: "13", name: "東京都", visitedAt: timestamp))
        }
        try context.save()
        return container
    }

    @Test func 復元確認では保存せず実行後も同じファイルを二重登録しない() async throws {
        let source = try container(withVisits: true)
        let data = try await VisitBackup.export(from: source)
        let target = try container()
        let file = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".json")
        try data.write(to: file)
        defer { try? FileManager.default.removeItem(at: file) }
        let preview = try await VisitBackup.preview(file: file, in: target)
        // 選択したファイルを差し替えられても確認済みの内容だけを保存する。
        try Data("broken".utf8).write(to: file)
        #expect(preview.placeCount == 1)
        #expect(preview.prefectureCount == 1)
        #expect(try target.mainContext.fetchCount(FetchDescriptor<SavedPlace>()) == 0)
        let restored = try await VisitBackup.restore(preview, in: target)
        #expect(restored == 2)
        let context = ModelContext(target)
        let place = try #require(context.fetch(FetchDescriptor<SavedPlace>()).first)
        #expect(place.savedAt == timestamp)
        #expect(place.firstVisitedAt == nil)
        #expect(place.visitCount == nil)
        #expect(place.municipality?.code == "13101")
        #expect(place.latitude == 35 && place.longitude == 139)
        let prefecture = try #require(context.fetch(FetchDescriptor<VisitedPrefecture>()).first)
        #expect(prefecture.name == "東京都")
        #expect(prefecture.visitedAt == timestamp)
        let second = try VisitBackup.preview(data: data, in: target)
        #expect(second.count == 0)
        #expect(second.skipped == 2)
    }

    @Test func 既存の形式で初訪問日と記録回数を復元できる() async throws {
        let source = try container(withVisits: true)
        let original = try #require(source.mainContext.fetch(FetchDescriptor<SavedPlace>()).first)
        original.firstVisitedAt = timestamp.addingTimeInterval(-3600)
        original.visitCount = 3
        try source.mainContext.save()
        let data = try await VisitBackup.export(from: source)
        let target = try container()
        let preview = try VisitBackup.preview(data: data, in: target)
        _ = try await VisitBackup.restore(preview, in: target)
        let restored = try #require(target.mainContext.fetch(FetchDescriptor<SavedPlace>()).first)
        #expect(restored.firstVisitedAt == original.firstVisitedAt)
        #expect(restored.visitCount == 3)
    }

    @Test func 破損と未対応形式と不正な記録は全件中止する() throws {
        let target = try container()
        let valid = #"{"code":"13101","address":"千代田区","latitude":35,"longitude":139,"savedAt":1700000000}"#
        let json = """
        {"format":"yorimichi-visits","version":1,"places":[\(valid),\(valid)],"prefectures":[{"code":"13","visitedAt":1700000000}]}
        """
        let plan = try VisitBackup.preview(data: Data(json.utf8), in: target)
        #expect(plan.count == 2)
        #expect(plan.skipped == 1)
        let invalid = [
            "broken",
            json.replacingOccurrences(of: #""savedAt""#, with: #""visitCount":0,"savedAt""#),
            json.replacingOccurrences(of: #""savedAt""#, with: #""visitCount":2147483648,"savedAt""#),
            json.replacingOccurrences(of: #""savedAt""#, with: #""firstVisitedAt":1700000010,"visitCount":2,"savedAt""#),
            json.replacingOccurrences(of: "yorimichi-visits", with: "other"),
            json.replacingOccurrences(of: #""version":1"#, with: #""version":2"#),
            json.replacingOccurrences(of: "13101", with: "00000"),
            json.replacingOccurrences(of: ":35", with: ":91"),
            json.replacingOccurrences(of: ":139", with: ":-181"),
            json.replacingOccurrences(of: #""visitedAt":1700000000"#, with: #""visitedAt":-1"#),
            json.replacingOccurrences(of: "1700000000", with: "9999999999")
        ]
        for item in invalid {
            #expect(throws: VisitBackup.Failure.self) {
                try VisitBackup.preview(data: Data(item.utf8), in: target)
            }
        }
        #expect(try target.mainContext.fetchCount(FetchDescriptor<SavedPlace>()) == 0)
        #expect(try target.mainContext.fetchCount(FetchDescriptor<VisitedPrefecture>()) == 0)
    }

    @Test func 確認中に増えた既存記録は上書きせず再確認を求める() async throws {
        let source = try container(withVisits: true)
        let data = try await VisitBackup.export(from: source)
        let target = try container()
        let preview = try VisitBackup.preview(data: data, in: target)
        let context = target.mainContext
        let existing = VisitedPrefecture(code: "13", name: "東京都", visitedAt: timestamp.addingTimeInterval(600))
        context.insert(existing)
        try context.save()
        do {
            _ = try await VisitBackup.restore(preview, in: target)
            Issue.record("確認後に記録が変化しても保存された")
        } catch VisitBackup.Failure.changed {
            let refreshed = try VisitBackup.preview(data: data, in: target)
            #expect(refreshed.count == 1)
            #expect(refreshed.skipped == 1)
            let count = try await VisitBackup.restore(refreshed, in: target)
            #expect(count == 1)
        }
        let readContext = ModelContext(target)
        let saved = try readContext.fetch(FetchDescriptor<VisitedPrefecture>())
        #expect(saved.count == 1)
        #expect(saved.first?.visitedAt == timestamp.addingTimeInterval(600))
    }
}
