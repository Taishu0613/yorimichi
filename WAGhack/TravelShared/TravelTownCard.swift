import AppIntents
import SwiftUI

/// 「よりみち」デザインの色。アプリ本体の白・ティール・黄色と、都市伝説の夜色にそろえる。
/// ロック画面の明暗に左右されないよう、固定の色で持つ。
nonisolated enum TravelPalette {
    static let ink = Color(red: 0.12, green: 0.14, blue: 0.16)
    static let muted = Color(red: 0.37, green: 0.40, blue: 0.44)
    static let yellow = Color(red: 1, green: 0.87, blue: 0.32)
    static let teal = Color(red: 0.05, green: 0.51, blue: 0.59)
    static let visited = Color(red: 0.07, green: 0.63, blue: 0.72)
    static let sea = Color(red: 0.92, green: 0.97, blue: 0.98)
    static let land = Color(red: 0.75, green: 0.90, blue: 0.93)
    static let marker = Color(red: 0.80, green: 0.93, blue: 0.95)

    static let night = Color(red: 0.18, green: 0.16, blue: 0.24)
    static let onNight = Color(red: 0.97, green: 0.96, blue: 0.93)
    static let nightMuted = Color(red: 0.79, green: 0.77, blue: 0.87)
    static let nightSea = Color(red: 0.23, green: 0.21, blue: 0.32)
    static let nightLand = Color(red: 0.36, green: 0.33, blue: 0.50)
    static let lilac = Color(red: 0.73, green: 0.69, blue: 1)
    static let nightMarker = Color(red: 0.42, green: 0.38, blue: 0.78)
}

/// 同じ街での再測位、読み物の切り替え、記録の更新では街名を動かさない。
struct TownChange: ViewModifier {
    let code: String?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        content
            .id(code)
            .transition(reduceMotion ? .opacity : .push(from: .trailing))
            .clipped()
            .animation(.easeInOut(duration: 0.32), value: code)
    }
}

/// 記録済みは黄色の面、未記録は点線。色だけに頼らず形でも見分けられるようにする。
struct TravelRecordPill: View {
    let isRecorded: Bool
    var night = false

    var body: some View {
        Group {
            if isRecorded {
                Label("記録済み", systemImage: "checkmark")
                    .foregroundStyle(TravelPalette.ink)
                    .padding(.horizontal, 8).padding(.vertical, 3)
                    .background(TravelPalette.yellow, in: Capsule())
            } else {
                Text("未記録")
                    .foregroundStyle(night ? TravelPalette.onNight : TravelPalette.teal)
                    .padding(.horizontal, 8).padding(.vertical, 3)
                    .overlay {
                        Capsule().strokeBorder(night ? TravelPalette.lilac : TravelPalette.teal,
                                               style: StrokeStyle(lineWidth: 1.4, dash: [4, 3]))
                    }
            }
        }
        .font(.caption2.weight(.heavy))
        .lineLimit(1)
        .fixedSize()
    }
}

/// 蛍光ペンを引いた街名。
struct TravelTownName: View {
    let name: String
    let font: Font
    let marker: Color

    var body: some View {
        Text(name)
            .font(font)
            .lineLimit(1)
            .minimumScaleFactor(0.6)
            .background(alignment: .bottom) {
                GeometryReader { box in
                    Capsule()
                        .fill(marker)
                        .frame(width: box.size.width + 8, height: box.size.height * 0.36)
                        .rotationEffect(.degrees(-1.3))
                        .offset(x: -4, y: box.size.height * 0.58)
                }
                .accessibilityHidden(true)
            }
            .padding(.horizontal, 4)
    }
}

/// 県と踏破率、または測位の状態。ロック画面ではカードの上端、展開したDynamic Islandではカメラの左に置く。
struct TravelStatusText: View {
    let place: TravelAttributes.ContentState
    let isStale: Bool

    var body: some View {
        Text(text)
            .font(.caption.weight(.bold))
            .lineLimit(1)
            .minimumScaleFactor(0.7)
    }

    private var text: String {
        if place.prefectureCode.isEmpty { return "よりみち" }
        if !isStale, let guide = place.guide { return place.prefecture + "　踏破率 " + guide.percentage }
        return isStale ? place.prefecture + "　現在地を確認中" : "現在地を確認中"
    }
}

/// ロック画面と展開したDynamic Islandの「よりみち」デザイン。アプリからも見本として描けるよう、共有側に置く。
struct TravelTownCard: View {
    let place: TravelAttributes.ContentState
    let tripID: String
    let isStale: Bool
    var inIsland = false

    private var night: Bool { place.guide.map { $0.showsLegend && $0.legend != nil } ?? false }
    private var recorded: Bool { place.guide?.isRecorded == true }
    private var ink: Color { night ? TravelPalette.onNight : TravelPalette.ink }
    private var muted: Color { night ? TravelPalette.nightMuted : TravelPalette.muted }
    private var mapWidth: CGFloat { inIsland ? 88 : 108 }
    /// 展開したDynamic Islandも全体で160ptまで。カメラの横の段を除いた残りに収める。
    private var height: CGFloat { inIsland ? 102 : 154 }

    static func background(night: Bool) -> Color { night ? TravelPalette.night : .white }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            // Dynamic Islandでは、県と記録の状態をカメラの左右に出す。
            if !inIsland {
                HStack(spacing: 6) {
                    TravelStatusText(place: place, isStale: isStale)
                        .foregroundStyle(muted)
                    Spacer(minLength: 0)
                    if place.guide != nil {
                        TravelRecordPill(isRecorded: recorded, night: night)
                    }
                }
            }
            TravelTownName(
                name: place.prefectureCode.isEmpty ? "現在地を確認中" : (place.municipality.isEmpty ? place.prefecture : place.municipality),
                font: inIsland ? .title3.weight(.black) : .title2.weight(.black),
                marker: night ? TravelPalette.nightMarker : (recorded ? TravelPalette.yellow : TravelPalette.marker)
            )
            .modifier(TownChange(code: place.guide?.code))
            .padding(.leading, -4)
            .padding(.top, inIsland ? 0 : 3)
            if let guide = place.guide {
                Text(guide.reading)
                    .font(inIsland ? .caption : .footnote)
                    .lineLimit(2)
                    .minimumScaleFactor(0.8)
                    .contentTransition(.opacity)
                    .padding(.top, inIsland ? 1 : 3)
                Spacer(minLength: 2)
                readingSwitch(guide)
            }
        }
        .foregroundStyle(ink)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: place.guide == nil ? .leading : .topLeading)
        .padding(.leading, mapWidth + 12)
        .padding(.trailing, 14)
        .padding(.vertical, inIsland ? 6 : 9)
        .frame(height: height)
        .background(alignment: .leading) {
            TravelTownMap(
                prefectureCode: place.prefectureCode, municipalityCode: place.guide?.code ?? "",
                isRecorded: recorded, night: night,
                size: CGSize(width: mapWidth, height: height), side: inIsland ? 140 : 190
            )
            .id(place.guide?.code)
            .transition(.opacity)
            .animation(.easeInOut(duration: 0.32), value: place.guide?.code)
            .accessibilityHidden(true)
        }
        .background(Self.background(night: night))
        .clipShape(RoundedRectangle(cornerRadius: inIsland ? 18 : 22, style: .continuous))
        // ライブアクティビティは高さ160ptで切られる。読み物と切り替えが欠けない大きさまでに抑える。
        .dynamicTypeSize(...(inIsland ? DynamicTypeSize.large : .xLarge))
        .environment(\.colorScheme, night ? .dark : .light)
        .privacySensitive()
    }

    /// 今どちらを読んでいるかと、もう片方があることを1つの部品で見せる。都市伝説がない街では見出しだけにする。
    @ViewBuilder
    private func readingSwitch(_ guide: TravelAttributes.Guide) -> some View {
        if guide.legend == nil {
            Label("みどころ", systemImage: "sparkles")
                .font(.caption.weight(.heavy))
                .foregroundStyle(TravelPalette.teal)
                .padding(.vertical, 4)
        } else {
            Button(intent: TravelLegendIntent(tripID: tripID, code: guide.code)) {
                HStack(spacing: 0) {
                    segment("みどころ", symbol: "sparkles", selected: !night)
                    segment("都市伝説", symbol: "moon.stars.fill", selected: night)
                }
                .padding(2)
                .background(night ? Color.white.opacity(0.12) : TravelPalette.visited.opacity(0.14), in: Capsule())
                .contentShape(Capsule())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(night ? "みどころを表示" : "都市伝説を表示")
        }
    }

    private func segment(_ title: String, symbol: String, selected: Bool) -> some View {
        Label(title, systemImage: symbol)
            .font(.caption.weight(.heavy))
            .labelStyle(.titleAndIcon)
            .foregroundStyle(selected ? (night ? TravelPalette.night : .white) : muted)
            .fixedSize()
            .padding(.horizontal, inIsland ? 9 : 10)
            .padding(.vertical, inIsland ? 3 : 4)
            .background(selected ? (night ? TravelPalette.lilac : TravelPalette.teal) : .clear, in: Capsule())
    }
}
