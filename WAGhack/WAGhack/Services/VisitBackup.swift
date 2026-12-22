import Foundation
import SwiftData

/// モデルの内部IDは端末ごとに異なるため、行政区域コードだけを外部キーにする。
nonisolated struct VisitBackup: Codable, Sendable {
    struct Place: Codable, Sendable {
        let code: String
        let address: String
        let latitude: Double
        let longitude: Double
        let savedAt: Date
        // v1の任意項目。旧形式の記録は最終訪問だけが確実に分かる。
        var firstVisitedAt: Date?
        var visitCount: Int?
    }

    struct Prefecture: Codable, Sendable {
        let code: String
        let visitedAt: Date
    }

    let format: String
    let version: Int
    let places: [Place]
    let prefectures: [Prefecture]

    enum Failure: LocalizedError {
        case unsupported, tooLarge, invalidRecord, unknownCode, changed

        var errorDescription: String? {
            switch self {
            case .unsupported: "よりみちで読み込める形式のバックアップではありません。"
            case .tooLarge: "バックアップの容量が上限の8MBを超えています。"
            case .invalidRecord: "住所・座標・訪問日時・訪問回数のいずれかが正しくありません。"
            case .unknownCode: "この端末の市区町村マスタと照合できない記録があります。"
            case .changed: "確認中に記録が変わりました。ファイルを選び直してください。"
            }
        }
    }

    private static let byteLimit = 8 * 1024 * 1024

    /// 確認後にファイルが変更されても、表示していない内容を保存しない。
    struct Preview: Identifiable, Sendable {
        let id = UUID()
        fileprivate let backup: VisitBackup
        fileprivate let newPlaces: [Place]
        fileprivate let newPrefectures: [Prefecture]

        var placeCount: Int { newPlaces.count }
        var prefectureCount: Int { newPrefectures.count }
        var count: Int { placeCount + prefectureCount }
        var skipped: Int { backup.places.count + backup.prefectures.count - count }
    }

    @concurrent
    static func export(from container: ModelContainer) async throws -> Data {
        let context = ModelContext(container)
        let places = try context.fetch(FetchDescriptor<SavedPlace>()).map { place in
            guard let code = place.municipality?.code else { throw Failure.unknownCode }
            return Place(code: code, address: place.address, latitude: place.latitude,
                         longitude: place.longitude, savedAt: place.savedAt,
                         firstVisitedAt: place.firstVisitedAt, visitCount: place.visitCount)
        }
        let prefectures = try context.fetch(FetchDescriptor<VisitedPrefecture>()).map {
            Prefecture(code: $0.code, visitedAt: $0.visitedAt)
        }
        let backup = VisitBackup(format: "yorimichi-visits", version: 1, places: places, prefectures: prefectures)
        try backup.validate()
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .secondsSince1970
        let data = try encoder.encode(backup)
        guard data.count <= byteLimit else { throw Failure.tooLarge }
        return data
    }

    @concurrent
    static func preview(file: URL, in container: ModelContainer) async throws -> Preview {
        let scoped = file.startAccessingSecurityScopedResource()
        defer { if scoped { file.stopAccessingSecurityScopedResource() } }
        guard try file.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile == true else {
            throw Failure.unsupported
        }
        let handle = try FileHandle(forReadingFrom: file)
        defer { handle.closeFile() }
        // 外部から渡されるファイルはサイズ情報を信用せず、上限を超えた時点で読み込みを止める。
        var data = Data()
        while let block = try handle.read(upToCount: 64 * 1024), !block.isEmpty {
            try Task.checkCancellation()
            data.append(block)
            guard data.count <= byteLimit else { throw Failure.tooLarge }
        }
        return try preview(data: data, in: container)
    }

    static func preview(data: Data, in container: ModelContainer) throws -> Preview {
        guard data.count <= byteLimit else { throw Failure.tooLarge }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .secondsSince1970
        let backup: Self
        do {
            backup = try decoder.decode(Self.self, from: data)
        } catch {
            throw Failure.unsupported
        }
        let context = ModelContext(container)
        let master = try Master(context: context)
        return try backup.plan(in: context, master: master)
    }

    @concurrent
    static func restore(_ confirmed: Preview, in container: ModelContainer) async throws -> Int {
        // 確認画面の表示中に増減した記録を反映するため、保存直前に別のコンテキストで照合する。
        let context = ModelContext(container)
        context.autosaveEnabled = false
        let master = try Master(context: context)
        let plan = try confirmed.backup.plan(in: context, master: master)
        guard plan.newPlaces.map(\.code) == confirmed.newPlaces.map(\.code),
              plan.newPrefectures.map(\.code) == confirmed.newPrefectures.map(\.code) else {
            throw Failure.changed
        }
        guard plan.count > 0 else { return 0 }
        do {
            for place in plan.newPlaces {
                guard let municipality = master.towns[place.code] else { throw Failure.unknownCode }
                let record = SavedPlace(address: place.address, latitude: place.latitude,
                                        longitude: place.longitude, savedAt: place.savedAt, municipality: municipality)
                record.firstVisitedAt = place.firstVisitedAt
                record.visitCount = place.visitCount
                context.insert(record)
            }
            for prefecture in plan.newPrefectures {
                guard let name = master.prefectureNames[prefecture.code] else { throw Failure.unknownCode }
                context.insert(VisitedPrefecture(code: prefecture.code, name: name, visitedAt: prefecture.visitedAt))
            }
            try Task.checkCancellation()
            try context.save()
            return plan.count
        } catch {
            context.rollback()
            throw error
        }
    }

    private struct Master {
        var towns: [String: Municipality] = [:]
        var prefectureNames: [String: String] = [:]

        init(context: ModelContext) throws {
            var descriptor = FetchDescriptor<Municipality>()
            descriptor.propertiesToFetch = [\.code, \.isPrefecture, \.prefectureName, \.prefectureCode]
            for area in try context.fetch(descriptor) {
                prefectureNames[area.prefectureCode] = area.prefectureName
                if !area.isPrefecture { towns[area.code] = area }
            }
        }
    }

    private func validate() throws {
        guard format == "yorimichi-visits", version == 1 else { throw Failure.unsupported }
        // 端末間のわずかな時計のずれは許容する。
        let validDates = Date(timeIntervalSince1970: 0)...Date.now.addingTimeInterval(300)
        for place in places {
            if let count = place.visitCount, !(1...Int(Int32.max)).contains(count) {
                throw Failure.invalidRecord
            }
            if let first = place.firstVisitedAt {
                guard let count = place.visitCount, validDates.contains(first), first <= place.savedAt,
                      count > 1 || first == place.savedAt else { throw Failure.invalidRecord }
            }
            guard validDates.contains(place.savedAt), (-90...90).contains(place.latitude),
                  (-180...180).contains(place.longitude), !place.address.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            else { throw Failure.invalidRecord }
        }
        guard prefectures.allSatisfy({ validDates.contains($0.visitedAt) }) else { throw Failure.invalidRecord }
    }

    private func plan(in context: ModelContext, master: Master) throws -> Preview {
        // 重複分を除く前に全件を検証する。既存分に壊れた行があっても部分成功にしない。
        try validate()
        guard places.allSatisfy({ master.towns[$0.code] != nil }),
              prefectures.allSatisfy({ master.prefectureNames[$0.code] != nil }) else { throw Failure.unknownCode }
        var existingPlaces = Set(try context.fetch(FetchDescriptor<SavedPlace>()).compactMap { $0.municipality?.code })
        var existingPrefectures = Set(try context.fetch(FetchDescriptor<VisitedPrefecture>()).map(\.code))
        return Preview(backup: self,
                       newPlaces: places.filter { existingPlaces.insert($0.code).inserted },
                       newPrefectures: prefectures.filter { existingPrefectures.insert($0.code).inserted })
    }
}
