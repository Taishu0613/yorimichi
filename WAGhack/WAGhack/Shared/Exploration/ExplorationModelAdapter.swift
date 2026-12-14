import Foundation

extension ExplorationProgressCalculator {
    @MainActor
    func summarize(
        models: [Municipality],
        savedPlaces: [SavedPlace],
        visitedPrefectures: [VisitedPrefecture] = []
    ) -> ExplorationSummary {
        ExplorationInput(municipalities: models, savedPlaces: savedPlaces, visitedPrefectures: visitedPrefectures).summarize()
    }
}

/// 記録は同じモデルの訪問先を書き換えられるため、コードを値として控える。
/// マスタは起動時にだけ同期される。コード順のQuery配列を保持し、同じ配列なら
/// 毎回約2千件のモデルから地名やコードを読み出さずに済ませる。
struct ExplorationInput: Equatable {
    private let models: [Municipality]
    let visitedCodes: Set<String>
    private let prefectureCodes: Set<String>

    @MainActor
    init(municipalities: [Municipality], savedPlaces: [SavedPlace], visitedPrefectures: [VisitedPrefecture]) {
        models = municipalities
        visitedCodes = Set(savedPlaces.compactMap { $0.municipality?.code })
        prefectureCodes = Set(visitedPrefectures.map(\.code))
    }

    @MainActor
    func summarize() -> ExplorationSummary {
        let entries = models.map { municipality in
            ExplorationMunicipality(
                code: municipality.code, name: municipality.municipalityName,
                prefectureCode: municipality.prefectureCode,
                prefectureName: municipality.prefectureName, isPrefecture: municipality.isPrefecture
            )
        }
        return ExplorationProgressCalculator().summarize(
            municipalities: entries,
            visitedCodes: visitedCodes,
            explicitlyVisitedPrefectureCodes: prefectureCodes
        )
    }
}
