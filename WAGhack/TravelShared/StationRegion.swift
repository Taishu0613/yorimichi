import SwiftUI

/// 路線を特定せず、都道府県コードだけで決める「よりみち」の配色。
nonisolated enum StationRegion: CaseIterable {
    case hokkaido, east, tokai, west, shikoku, kyushu, okinawa

    init(_ prefecture: String) {
        switch Int(prefecture) ?? 0 {
        case 1: self = .hokkaido
        case 16...18, 25...35: self = .west
        case 21...24: self = .tokai
        case 36...39: self = .shikoku
        case 40...46: self = .kyushu
        case 47: self = .okinawa
        default: self = .east
        }
    }

    var color: Color {
        switch self {
        case .hokkaido: Color(red: 0.58, green: 0.78, blue: 0.12)
        case .east: Color(red: 0, green: 0.43, blue: 0.21)
        case .tokai: Color(red: 1, green: 0.56, blue: 0.09)
        case .west: Color(red: 0.02, green: 0.34, blue: 0.72)
        case .shikoku: Color(red: 0.25, green: 0.76, blue: 0.95)
        case .kyushu: Color(red: 0.78, green: 0.07, blue: 0.14)
        case .okinawa: Color(red: 0, green: 0.74, blue: 0.66)
        }
    }

    var ink: Color {
        switch self {
        case .hokkaido, .tokai, .shikoku, .okinawa: .black
        default: .white
        }
    }
}

extension TravelAttributes.ContentState {
    var stationRegion: StationRegion { StationRegion(prefectureCode) }
    var stationTint: Color? { signStyle == .station ? stationRegion.color : nil }
    /// 小さなDynamic Islandの県の色。黒地で見えるよう、「よりみち」では明るいティールにする。
    var islandTint: Color? { signStyle == .yorimichi ? TravelPalette.visited : stationTint }
    var islandAccent: Color? { signStyle == .yorimichi ? TravelPalette.yellow : nil }
}
