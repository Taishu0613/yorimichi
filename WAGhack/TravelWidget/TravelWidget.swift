import ActivityKit
import SwiftUI
import WidgetKit

private typealias TravelContext = ActivityViewContext<TravelAttributes>

@main
struct TravelWidget: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: TravelAttributes.self) { context in
            TravelCard(context: context)
                .activityBackgroundTint(TravelCard.background(context.state))
                .activitySystemActionForegroundColor(TravelCard.usesLightText(context.state) ? .white : .black)
                .widgetURL(TravelDetailLink.url(for: context.state.guide))
        } dynamicIsland: { context in
            DynamicIsland {
                // 全体で160ptを超えた分は下から切られる。カメラの左右も使い、下段の読み物と切り替えを収める。
                DynamicIslandExpandedRegion(.leading) {
                    TravelIslandLeading(context: context)
                }
                DynamicIslandExpandedRegion(.trailing) {
                    TravelIslandTrailing(context: context)
                }
                // 下段を一続きに使い、長い市区町村名にも幅を確保する。
                DynamicIslandExpandedRegion(.bottom) {
                    TravelCard(context: context, inIsland: true)
                        .padding(.horizontal, 2)
                        .padding(.bottom, 3)
                }
            } compactLeading: {
                if let guide = context.state.guide {
                    TravelHighlight(prefectureCode: context.state.prefectureCode, municipalityCode: guide.code, isRecorded: guide.isRecorded, size: 22, tint: context.state.islandTint, accent: context.state.islandAccent)
                        .accessibilityLabel(Text(context.state.prefecture + (guide.isRecorded ? "、記録済み" : "、未記録")))
                } else {
                    TravelEmblem(context: context, size: 22)
                }
            } compactTrailing: {
                Group {
                    if context.state.prefectureCode.isEmpty {
                        Text("確認中")
                    } else {
                        Text(context.state.townLabel)
                            .modifier(TownChange(code: context.state.guide?.code))
                            .opacity(context.isStale ? 0.65 : 1)
                            .accessibilityHint(context.isStale ? "現在地を確認中" : "")
                    }
                }
                .font(.caption2.bold())
                .lineLimit(1)
                .minimumScaleFactor(0.75)
                .privacySensitive()
            } minimal: {
                if let guide = context.state.guide {
                    TravelHighlight(prefectureCode: context.state.prefectureCode, municipalityCode: guide.code, isRecorded: guide.isRecorded, size: 22, tint: context.state.islandTint, accent: context.state.islandAccent)
                        .accessibilityLabel(Text(context.state.townLabel + (guide.isRecorded ? "、記録済み" : "、未記録")))
                } else {
                    TravelEmblem(context: context, size: 22)
                }
            }
            .keylineTint(context.state.islandTint ?? .mint)
            .widgetURL(TravelDetailLink.url(for: context.state.guide))
        }
    }
}

private extension TravelAttributes.ContentState {
    var townLabel: String { municipality.isEmpty ? prefecture : municipality }
}

private struct TravelEmblem: View {
    let context: TravelContext
    let size: CGFloat
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        Group {
            if context.state.prefectureCode.isEmpty {
                Image(systemName: "location.magnifyingglass")
                    .resizable()
                    .accessibilityLabel("現在地を確認中")
            } else {
                Image("TravelShape" + context.state.prefectureCode)
                    .resizable()
                    .accessibilityLabel(Text(context.state.prefecture))
            }
        }
        .scaledToFit()
        .frame(width: size, height: size)
        .foregroundStyle(colorScheme == .dark ? Color.mint : Color(red: 0, green: 0.41, blue: 0.35))
        .privacySensitive()
    }
}

/// 展開したDynamic Islandのカメラの左。黒地に載るので、標識の色ではなく明るい文字にする。
private struct TravelIslandLeading: View {
    let context: TravelContext

    var body: some View {
        Group {
            if context.state.signStyle == .yorimichi {
                TravelStatusText(place: context.state, isStale: context.isStale)
                    .foregroundStyle(TravelPalette.onNight)
            } else if let guide = context.state.guide {
                TravelReadingLabel(guide: guide)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                    .foregroundStyle(TravelReadingButton.islandAccent(guide))
            }
        }
        .frame(maxHeight: .infinity)
        .padding(.leading, 6)
        .dynamicTypeSize(...DynamicTypeSize.large)
        .privacySensitive()
    }
}

/// 展開したDynamic Islandのカメラの右。
private struct TravelIslandTrailing: View {
    let context: TravelContext

    var body: some View {
        Group {
            if let guide = context.state.guide {
                if context.state.signStyle == .yorimichi {
                    TravelRecordPill(isRecorded: guide.isRecorded, night: true)
                } else if guide.legend != nil {
                    TravelReadingButton(guide: guide, tripID: context.activityID, accent: TravelReadingButton.islandAccent(guide), verticalPadding: 3)
                        .foregroundStyle(.white)
                }
            }
        }
        .frame(maxHeight: .infinity)
        .padding(.trailing, 6)
        .dynamicTypeSize(...DynamicTypeSize.large)
        .privacySensitive()
    }
}

/// 標識のデザインで、今どちらを読んでいるかの見出し。
private struct TravelReadingLabel: View {
    let guide: TravelAttributes.Guide

    var body: some View {
        Label(guide.showsLegend ? "怪奇・都市伝説" : "みどころ",
              systemImage: guide.showsLegend ? "moon.stars.fill" : "sparkles")
            .font(.caption.bold())
    }
}

/// 標識のデザインで、もう片方の読み物へ切り替えるボタン。
private struct TravelReadingButton: View {
    let guide: TravelAttributes.Guide
    let tripID: String
    let accent: Color
    let verticalPadding: CGFloat

    static func islandAccent(_ guide: TravelAttributes.Guide) -> Color {
        guide.showsLegend ? Color(red: 1, green: 0.91, blue: 0.58) : .white
    }

    var body: some View {
        Button(intent: TravelLegendIntent(tripID: tripID, code: guide.code)) {
            Label(guide.showsLegend ? "みどころ" : "都市伝説", systemImage: "arrow.left.arrow.right")
                .font(.caption.bold())
                .labelStyle(.titleAndIcon)
                .fixedSize()
                .padding(.vertical, verticalPadding)
                .padding(.horizontal, 10)
                .background(accent.opacity(0.17), in: Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(guide.showsLegend ? "みどころを表示" : "都市伝説を表示")
    }
}

private struct TravelCard: View {
    let context: TravelContext
    var inIsland = false

    // 切り替え時にも県の形とボタンが動かないよう、2つの読み物で同じ配置を使う。
    private var condensed: Bool { inIsland }
    static let signGreen = Color(red: 0, green: 0.32, blue: 0.23)

    static func usesLightText(_ place: TravelAttributes.ContentState) -> Bool {
        switch place.signStyle {
        case .yorimichi: place.guide?.showsLegend == true && place.guide?.legend != nil
        case .road: true
        case .station: false
        }
    }

    static func background(_ place: TravelAttributes.ContentState) -> Color {
        switch place.signStyle {
        case .yorimichi: TravelTownCard.background(night: usesLightText(place))
        case .road: signGreen
        case .station: .white
        }
    }

    private var horizontalInset: CGFloat { condensed ? 12 : 18 }
    private var station: Bool { context.state.signStyle == .station }
    private var accent: Color {
        if station { return context.state.guide?.showsLegend == true ? .indigo : Self.signGreen }
        return context.state.guide?.showsLegend == true ? Color(red: 1, green: 0.91, blue: 0.58) : .white
    }

    var body: some View {
        if context.state.signStyle == .yorimichi {
            TravelTownCard(place: context.state, tripID: context.activityID, isStale: context.isStale, inIsland: inIsland)
        } else {
            sign
        }
    }

    private var sign: some View {
        VStack(alignment: .leading, spacing: condensed ? 1 : 3) {
            if station {
                stationHeader
            } else {
                roadHeader
            }
            if let guide = context.state.guide {
                // Dynamic Islandでは、見出しと切り替えをカメラの左右に出す。
                if !inIsland {
                    HStack(spacing: 8) {
                        TravelReadingLabel(guide: guide)
                            .foregroundStyle(accent)
                        Spacer(minLength: 4)
                        if guide.legend != nil {
                            TravelReadingButton(guide: guide, tripID: context.activityID, accent: accent, verticalPadding: 5)
                        }
                    }
                }
                HStack(spacing: 4) {
                    Text(guide.reading)
                        .font(.caption)
                        .lineLimit(2, reservesSpace: true)
                        .minimumScaleFactor(0.85)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .contentTransition(.opacity)
                    Image(systemName: "chevron.right")
                        .font(.caption2.bold())
                        .foregroundStyle(.secondary)
                        .accessibilityHidden(true)
                }
            }
        }
        .foregroundStyle(station ? Color.black : Color.white)
        .environment(\.colorScheme, station ? .light : .dark)
        .padding(.horizontal, horizontalInset)
        .padding(.vertical, station ? (condensed ? 5 : 8) : (condensed ? 7 : 12))
        .background(station ? Color.white : Self.signGreen, in: RoundedRectangle(cornerRadius: condensed ? 15 : 20))
        .clipShape(RoundedRectangle(cornerRadius: condensed ? 15 : 20))
        // ライブアクティビティは高さ160ptで切られる。読み物とボタンが欠けない大きさまでに抑える。
        .dynamicTypeSize(...DynamicTypeSize.xLarge)
        .overlay {
            if !station {
                RoundedRectangle(cornerRadius: condensed ? 12 : 16)
                .strokeBorder(.white, lineWidth: condensed ? 1.5 : 2)
                .padding(condensed ? 3 : 5)
                .allowsHitTesting(false)
            }
        }
        .privacySensitive()
    }

    @ViewBuilder
    private var headerMap: some View {
        let place = context.state
        if let guide = place.guide {
            let left: CGFloat = station ? horizontalInset : (condensed ? 7 : 10)
            let top: CGFloat = station ? (condensed ? 5 : 8) : (condensed ? 2 : 4)
            let height: CGFloat = station ? (condensed ? 36 : 48) : (condensed ? 38 : 54)
            let frame = CGSize(width: (condensed ? 43 : 60) + left, height: height + top)
            let map = TravelHighlight(
                prefectureCode: place.prefectureCode, municipalityCode: guide.code,
                isRecorded: guide.isRecorded, size: condensed ? 54 : 76,
                tint: place.stationTint, header: frame,
                stationSize: station ? (condensed ? 90 : 120) : nil
            )
            map
                .offset(map.headerOffset)
                .frame(width: frame.width, height: frame.height, alignment: .topLeading)
                .clipped()
                .id(guide.code)
                .transition(.opacity)
                .animation(.easeInOut(duration: 0.32), value: guide.code)
                .padding(.leading, -left)
                .padding(.top, -top)
                .accessibilityHidden(true)
        } else {
            TravelEmblem(context: context, size: station ? 32 : (condensed ? 36 : 48))
        }
    }

    private var roadHeader: some View {
        HStack(spacing: 10) {
            headerMap
            Rectangle().fill(.white.opacity(0.75))
                .frame(width: 1, height: condensed ? 32 : 46)
            VStack(alignment: .leading, spacing: condensed ? 1 : 3) {
                HStack(spacing: 5) {
                    if context.state.prefectureCode.isEmpty {
                        Label("よりみち", systemImage: "figure.walk")
                    } else {
                        Text(context.state.prefecture)
                        if let guide = context.state.guide {
                            Text("踏破率 " + guide.percentage)
                        }
                        Spacer(minLength: 0)
                        if context.isStale { Text("現在地を確認中") }
                    }
                }
                .font(.caption.weight(.medium))
                .foregroundStyle(.white.opacity(0.9))
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                HStack(spacing: 5) {
                    Text(context.state.prefectureCode.isEmpty ? "現在地を確認中" : context.state.townLabel)
                        .font(condensed ? .headline : .title2.weight(.heavy))
                        .lineLimit(1)
                        .minimumScaleFactor(0.6)
                        .modifier(TownChange(code: context.state.guide?.code))
                    if let guide = context.state.guide {
                        Label(guide.isRecorded ? "記録済み" : "未記録",
                              systemImage: guide.isRecorded ? "checkmark.circle.fill" : "circle")
                            .font(.caption2.bold())
                            .labelStyle(.titleAndIcon)
                            .fixedSize()
                            .padding(.horizontal, 6)
                            .padding(.vertical, 4)
                            .background((guide.isRecorded ? Color.orange : Color.white).opacity(0.22), in: Capsule())
                    }
                }
                if !condensed, let fraction = context.state.guide?.progress {
                    ProgressView(value: fraction)
                        .progressViewStyle(.linear)
                        .tint(accent)
                        .accessibilityHidden(true)
                }
            }
        }
    }

    private var stationHeader: some View {
        let place = context.state
        return VStack(spacing: 0) {
            HStack(spacing: 6) {
                headerMap
                VStack(spacing: 0) {
                    Text(place.prefectureCode.isEmpty ? "現在地を確認中" : place.townLabel)
                        .font(condensed ? .headline : .title2.weight(.black))
                    if let roman = place.townRoman {
                        Text(roman).font(.system(size: condensed ? 10 : 12, weight: .semibold)).foregroundStyle(.secondary)
                    }
                }
                .frame(maxWidth: .infinity)
                .modifier(TownChange(code: place.guide?.code))
                if let guide = place.guide {
                    VStack(spacing: 2) {
                        Text(place.prefecture).font(.caption.bold())
                        Label(guide.isRecorded ? "記録済み" : "未記録",
                              systemImage: guide.isRecorded ? "checkmark.circle.fill" : "circle")
                            .foregroundStyle(Self.signGreen)
                            .font(.caption2.bold())
                    }
                    .fixedSize()
                }
            }
            .lineLimit(1).minimumScaleFactor(0.6)
            if let guide = place.guide {
                HStack(spacing: 5) {
                    if let previous = place.previousTown {
                        Image(systemName: "arrow.left").accessibilityHidden(true)
                        Text(previous).accessibilityLabel("ひとつ前の街、" + previous)
                    }
                    Spacer(minLength: 0)
                    if context.isStale { Text("現在地を確認中").layoutPriority(2) }
                    Text("踏破率 " + guide.percentage).layoutPriority(1)
                    Image(systemName: "arrow.right").accessibilityHidden(true)
                }
                .font(.system(size: condensed ? 10 : 11, weight: .bold))
                .lineLimit(1).minimumScaleFactor(0.7)
                .foregroundStyle(place.stationRegion.ink)
                .padding(.horizontal, 9)
                .frame(height: condensed ? 15 : 18)
                .background {
                    place.stationRegion.color
                        .padding(.horizontal, -horizontalInset)
                        .animation(.easeInOut(duration: 0.32), value: place.prefectureCode)
                }
            }
        }
    }
}
