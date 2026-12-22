import Foundation
import SwiftData
import os

@MainActor
enum VisitQuery {
    enum Failure: LocalizedError {
        case notReady
        case unreadable

        var errorDescription: String? {
            switch self {
            case .notReady:
                return "よりみちを開いて、地図の準備が終わってからもう一度お試しください。"
            case .unreadable:
                return "旅の記録を読み込めませんでした。もう一度お試しください。"
            }
        }
    }

    static func read(from container: ModelContainer) throws -> Int {
        try query(from: container) { summary, _ in summary.progress.visited }
    }

    static func progress(in code: String, from container: ModelContainer) throws -> PrefectureExploration {
        try query(from: container) { summary, _ in
            guard let area = summary.prefectures.first(where: { $0.code == code }) else { throw Failure.notReady }
            return area
        }
    }

    static func unvisited(in code: String, from container: ModelContainer) throws -> [String] {
        try query(from: container) { summary, _ in
            guard let prefecture = summary.prefectures.first(where: { $0.code == code }) else {
                throw Failure.notReady
            }
            return prefecture.municipalities
                .filter { !prefecture.visitedCodes.contains($0.code) }
                .map(\.shortcutName)
        }
    }

    static func recorded(in interval: DateInterval, from container: ModelContainer) throws -> [String] {
        try query(from: container) { summary, places in
            // 過去の重複行が残っていても、最新の保存日時だけで期間を判定する。
            var latest: [String: Date] = [:]
            for place in places {
                guard let code = place.municipality?.code else { continue }
                latest[code] = max(latest[code] ?? .distantPast, place.savedAt)
            }

            let visits = summary.prefectures.flatMap(\.visitedMunicipalities)
                .compactMap { municipality -> (date: Date, code: String, name: String)? in
                    guard let date = latest[municipality.code],
                          date >= interval.start, date < interval.end else { return nil }
                    return (date, municipality.code, municipality.prefectureName + municipality.shortcutName)
                }
            return visits.sorted { lhs, rhs in
                if lhs.date == rhs.date { return lhs.code < rhs.code }
                return lhs.date > rhs.date
            }.map { $0.name }
        }
    }

    private static func query<Result>(
        from container: ModelContainer,
        _ result: (ExplorationSummary, [SavedPlace]) throws -> Result
    ) throws -> Result {
        // 画面で編集中の未保存データは含めず、実行時点で保存済みの記録だけを読む。
        let context = ModelContext(container)
        let municipalities: [Municipality]
        let places: [SavedPlace]
        do {
            // 未訪問の区も見ないと、政令市の親行を集計から除外できない。ガイド本文は取得しない。
            municipalities = try context.fetch(Municipality.summaryDescriptor())
            places = try context.fetch(FetchDescriptor<SavedPlace>())
        } catch {
            Logger(subsystem: "com.wakasugi.yorimichi", category: "AppIntents")
                .error("旅の記録の取得失敗: \(String(describing: error), privacy: .private)")
            throw Failure.unreadable
        }

        let summary = ExplorationProgressCalculator().summarize(
            models: municipalities, savedPlaces: places
        )
        guard !summary.eligibleCodes.isEmpty else { throw Failure.notReady }
        return try result(summary, places)
    }
}

private extension ExplorationMunicipality {
    var shortcutName: String {
        // 同じ道内に泊村が2つある。片方だけが結果に残る場合も区別する。
        switch code {
        case "01403": "古宇郡" + name
        case "01696": "国後郡" + name
        default: name
        }
    }
}
