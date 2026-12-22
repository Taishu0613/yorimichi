import Foundation

enum RecordOrder: String, CaseIterable, Identifiable {
    case recent = "最近訪れた順"
    case highest = "踏破率が高い順"
    case lowest = "踏破率が低い順"
    case north = "北海道から沖縄の順"

    var id: Self { self }

    func sorted(_ areas: [PrefectureExploration], lastVisit: [String: Date]) -> [PrefectureExploration] {
        areas.sorted { a, b in
            switch self {
            case .recent:
                let lhs = lastVisit[a.code] ?? .distantPast
                let rhs = lastVisit[b.code] ?? .distantPast
                if lhs != rhs { return lhs > rhs }
            case .highest, .lowest:
                let lhs = a.progress.fraction
                let rhs = b.progress.fraction
                if lhs != rhs { return self == .highest ? lhs > rhs : lhs < rhs }
            case .north: break
            }
            return a.code < b.code
        }
    }

    // 県だけの記録と市区町村の記録の両方を扱う。savedPlacesは新しい順。
    static func dates(places: [SavedPlace], prefectures: [VisitedPrefecture]) -> [String: Date] {
        var latest: [String: Date] = [:]
        for place in places {
            guard let code = place.municipality?.prefectureCode, latest[code] == nil else { continue }
            latest[code] = place.savedAt
        }
        for area in prefectures {
            latest[area.code] = max(area.visitedAt, latest[area.code] ?? .distantPast)
        }
        return latest
    }
}

enum RecordRegion: String, CaseIterable, Identifiable {
    case all = "全地方", hokkaido = "北海道", tohoku = "東北", kanto = "関東"
    case chubu = "中部", kinki = "近畿", chugoku = "中国", shikoku = "四国", kyushu = "九州・沖縄"

    var id: Self { self }

    static func region(_ code: String) -> Self {
        switch Int(code) ?? 0 {
        case 1: .hokkaido
        case 2...7: .tohoku
        case 8...14: .kanto
        case 15...23: .chubu
        case 24...30: .kinki
        case 31...35: .chugoku
        case 36...39: .shikoku
        case 40...47: .kyushu
        default: .all
        }
    }
}
