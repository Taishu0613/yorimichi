import Foundation
import SwiftData
import Observation

/// 永続データの正本はSwiftData。集計結果を保存せず、最新のQuery結果から導出する。
@MainActor
@Observable
final class SavedPlacesStore {
    var deletionErrorMessage: String?
    private(set) var pendingDeletion: [SavedPlace] = []

    func requestDeletion(_ places: [SavedPlace]) {
        pendingDeletion = places
    }

    func cancelDeletion() {
        pendingDeletion = []
    }

    // 集計の控えは画面の`body`の中で書き換えるので、観測の対象から外す。観測していると、書き換えるたびに
    // その画面の描き直しが起き、描き直しがさらに描き直しを呼ぶ形になりうる(iOS 27の実機で、旅の記録から
    // 県を開くと画面が固まって強制終了された件の対策の1つ)。集計の結果は入力(@Query)から決まるので、見た目は変わらない。
    @ObservationIgnored private var cachedInput: ExplorationInput?
    @ObservationIgnored private var cachedSummary: ExplorationSummary?

    /// 訪問先を同件数で入れ替えても更新する。日時・座標だけの変更は踏破率に影響しない。
    func summary(
        municipalities: [Municipality],
        savedPlaces: [SavedPlace],
        visitedPrefectures: [VisitedPrefecture] = []
    ) -> ExplorationSummary {
        let input = ExplorationInput(municipalities: municipalities, savedPlaces: savedPlaces, visitedPrefectures: visitedPrefectures)
        if let cachedSummary, cachedInput == input { return cachedSummary }
        let summary = input.summarize()
        cachedInput = input
        cachedSummary = summary
        return summary
    }

    func excludedPlaces(_ places: [SavedPlace], summary: ExplorationSummary) -> [SavedPlace] {
        places.filter { place in
            guard let code = place.municipality?.code else { return true }
            return !summary.eligibleCodes.contains(code)
        }
    }

    func delete(_ places: [SavedPlace], from context: ModelContext) {
        for place in places {
            context.delete(place)
        }
        do {
            try context.save()
        } catch {
            context.rollback()
            deletionErrorMessage = error.localizedDescription
        }
    }
}
