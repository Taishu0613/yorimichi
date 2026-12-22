import CoreLocation
import Foundation
import SwiftData

struct MapVisitResult {
    /// 記録後に何を伝えるべき結果か。見せ方(儀式シート・再記録ボタンの状態遷移など)の分岐はこれを基準にする。
    enum Kind {
        /// 都道府県内の市区町村の踏破率が25/50/75/100%を跨いだ。
        case milestone
        /// 初めての市区町村。
        case firstVisit
        /// 記録済みの市区町村を訪れ直しただけ(件数・踏破率は変わらない)。
        case update
    }

    let municipalityName: String
    let isFirstVisit: Bool
    let milestone: Int?
    /// この記録で初めて訪れた政令指定都市(区を記録して市も訪問済みになった)のマスタの行政区域コード。
    var firstDesignatedCityCode: String? = nil
    /// 記録した日時。初訪問なら、初めて訪れた日としてシェアのカードに載せる(訪問記録の日時は訪れ直すと書き換わるため)。
    var recordedAt: Date = .now

    /// 節目は初訪問でしか起きないが、初訪問より重い達成として祝うため、両方に当てはまる時は節目を優先する。
    var kind: Kind {
        if milestone != nil { return .milestone }
        if isFirstVisit { return .firstVisit }
        return .update
    }

    var title: String {
        if let milestone { return "\(milestone)%踏破達成！" }
        if isFirstVisit { return "\(municipalityName)を初訪問！" }
        return "訪問記録を更新しました"
    }

    static func crossedMilestone(before: ExplorationCount, after: ExplorationCount) -> Int? {
        guard after.visited > before.visited, after.total > 0 else { return nil }
        return [25, 50, 75, 100].last { percentage in
            before.fraction < Double(percentage) / 100 && after.fraction >= Double(percentage) / 100
        }
    }
}

/// 保存成功を確認した後だけ、達成結果を返す。失敗時は変更を巻き戻す。
@MainActor
struct MapVisitRecorder {
    func record(_ visit: MunicipalityVisit, municipalities: [Municipality], context: ModelContext) throws -> MapVisitResult {
        let code = visit.municipality.prefectureCode
        let townCode = visit.municipality.code
        var query = FetchDescriptor<SavedPlace>(predicate: #Predicate { $0.municipality?.code == townCode })
        query.fetchLimit = 1
        if let existing = try context.fetch(query).first {
            // 再訪では踏破率も初訪問の対象も変わらない。
            existing.update(with: visit)
            try save(context)
            return MapVisitResult(municipalityName: visit.municipality.municipalityName,
                                  isFirstVisit: false, milestone: nil, recordedAt: existing.savedAt)
        }

        // 節目と政令市の初訪問はこの県だけで決まる。全国集計は画面側に任せる。
        let members = municipalities.filter { $0.prefectureCode == code }
        let savedPlaces = try context.fetch(FetchDescriptor<SavedPlace>(
            predicate: #Predicate { $0.municipality?.prefectureCode == code }
        ))
        let calculator = ExplorationProgressCalculator()
        let before = calculator.summarize(models: members, savedPlaces: savedPlaces)
        let place = SavedPlace(
            address: visit.localizedAddress,
            latitude: visit.location.coordinate.latitude,
            longitude: visit.location.coordinate.longitude,
            municipality: visit.municipality
        )
        place.firstVisitedAt = place.savedAt
        place.visitCount = 1
        context.insert(place)
        try save(context)
        let after = calculator.summarize(models: members, savedPlaces: savedPlaces + [place])
        let previousProgress = before.prefectures.first { $0.code == code }?.progress
        let currentProgress = after.prefectures.first { $0.code == code }?.progress
        var milestone: Int?
        if let previousProgress, let currentProgress {
            milestone = MapVisitResult.crossedMilestone(before: previousProgress, after: currentProgress)
        }
        let city = after.designatedCities.first { city in
            city.code == visit.municipality.code || city.wards.contains { $0.code == visit.municipality.code }
        }
        let isFirstCityVisit = city.map { city in
            city.isVisited && before.designatedCities.first { $0.code == city.code }?.isVisited != true
        } ?? false
        return MapVisitResult(municipalityName: visit.municipality.municipalityName,
                              isFirstVisit: true, milestone: milestone,
                              firstDesignatedCityCode: isFirstCityVisit ? city?.code : nil,
                              recordedAt: place.savedAt)
    }

    private func save(_ context: ModelContext) throws {
        do {
            try context.save()
        } catch {
            context.rollback()
            throw error
        }
    }
}
