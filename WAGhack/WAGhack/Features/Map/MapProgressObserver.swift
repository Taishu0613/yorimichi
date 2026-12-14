import SwiftUI

/// 地図のカメラやシートだけが変化した時には、訪問履歴を走査しない。
/// 親が渡す配列の差し替えはEquatableで、個々のモデルの値の変化はbodyで観測する。
struct MapProgressObserver: View, Equatable {
    let municipalities: [Municipality]
    let savedPlaces: [SavedPlace]
    let visitedPrefectures: [VisitedPrefecture]
    @Binding var snapshot: MapProgressSnapshot?

    static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.municipalities == rhs.municipalities
            && lhs.savedPlaces == rhs.savedPlaces
            && lhs.visitedPrefectures == rhs.visitedPrefectures
    }

    var body: some View {
        let latest = MapProgressSnapshot(
            municipalities: municipalities, savedPlaces: savedPlaces, visitedPrefectures: visitedPrefectures
        )
        Color.clear.onChange(of: latest, initial: true) { _, value in
            snapshot = value
        }
    }
}

struct MapProgressSnapshot: Equatable {
    let input: ExplorationInput
    let points: [BadgeVisitPoint]

    @MainActor
    init(municipalities: [Municipality], savedPlaces: [SavedPlace], visitedPrefectures: [VisitedPrefecture]) {
        input = ExplorationInput(
            municipalities: municipalities, savedPlaces: savedPlaces, visitedPrefectures: visitedPrefectures
        )
        points = savedPlaces.compactMap { place in
            place.municipality.map {
                BadgeVisitPoint(code: $0.code, latitude: place.latitude, longitude: place.longitude, recordedAt: place.savedAt)
            }
        }
    }
}

/// 色分けは訪問先の集合が変わったときにだけ作り直す。カメラ移動と再訪日時には依存しない。
struct MapProgressColors {
    let levels: [String: PrefectureConquestLevel]
    let completed: Set<String>
    let cities: DesignatedCityMapState
    let visitedCityWards: Set<String>

    init(_ summary: ExplorationSummary = ExplorationSummary(prefectures: [], eligibleCodes: [])) {
        let levels = Dictionary(uniqueKeysWithValues: summary.prefectures.map { ($0.code, PrefectureConquestLevel($0)) })
        self.levels = levels
        completed = Set(levels.compactMap { $0.value == .complete ? $0.key : nil })
        let cities = summary.designatedCities
        self.cities = DesignatedCityMapState(cities)
        visitedCityWards = Set(cities.filter(\.isVisited).flatMap { $0.wards.map(\.code) })
    }
}
