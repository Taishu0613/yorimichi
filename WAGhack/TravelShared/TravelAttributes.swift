import ActivityKit
import Foundation

nonisolated enum TravelSignStyle: String, CaseIterable, Sendable {
    case yorimichi, road, station
}

/// Widgetへは行政区域コードと短い案内だけを渡し、測位座標や訪問先一覧は渡さない。
nonisolated struct TravelAttributes: ActivityAttributes {
    struct Guide: Codable, Hashable, Sendable {
        let code: String
        let isRecorded: Bool
        let percentage: String
        let highlight: String
        let legend: String?
        var showsLegend = false
        // 旧バージョンの旅行は数値を持たないため、次に更新されるまで文字だけを表示する。
        var progress: Double? = nil

        var reading: String {
            if showsLegend, let legend { return legend }
            return highlight
        }
    }

    struct ContentState: Codable, Hashable, Sendable {
        let prefectureCode: String
        let prefecture: String
        let municipality: String
        let updatedAt: Date
        // 初回測位前と、旧ビルドから引き継いだ表示ではまだガイドがない。
        var guide: Guide?

        // 旧版から続いている旅行と未知のテーマは従来の高速道路風で描く。
        var townKana: String?
        var townRoman: String?
        // 旅行中の直前の街だけを保持。記録一覧や座標は参照しない。
        var previousTown: String?
        private(set) var signStyleName: String? = nil
        var signStyle: TravelSignStyle {
            get { signStyleName.flatMap(TravelSignStyle.init(rawValue:)) ?? .road }
            set { signStyleName = newValue.rawValue }
        }

        var confirmedPrefecture: String? {
            guard let guide, prefectureCode.count == 2, guide.code.hasPrefix(prefectureCode) else { return nil }
            return prefectureCode
        }

        func matchesTown(_ code: String?) -> Bool {
            guard let code, let guide else { return false }
            return guide.code == code
        }

        mutating func keepSelection(from previous: Self?) {
            signStyle = previous?.signStyle ?? .road
            if let previous, let old = previous.guide, let current = guide {
                previousTown = current.code == old.code ? previous.previousTown : previous.municipality
            }
            guard let guide, guide.legend != nil, previous?.guide?.code == guide.code else { return }
            self.guide?.showsLegend = previous?.guide?.showsLegend == true
        }

        mutating func toggleLegend(for code: String) -> Bool {
            guard guide?.code == code, guide?.legend != nil else { return false }
            guide?.showsLegend.toggle()
            return true
        }
    }
}
