import Foundation
import SwiftUI
import os

/// 県と市区町村は scripts/shapes.py の同じ投影座標を使う。
struct TravelHighlight: View {
    private let prefectureCode: String
    // ロック画面・Dynamic Islandともに記録済みは橙色、未記録は白。
    private let isRecorded: Bool
    private let size: CGFloat
    private let header: CGSize?
    private let isStationHeader: Bool
    let headerOffset: CGSize
    private let tint: Color?
    private let accent: Color?
    private let insetFill: Color
    private let bundle: Bundle
    private let outline: TravelOutline?
    @Environment(\.colorScheme) private var colorScheme

    init(prefectureCode: String, municipalityCode: String, isRecorded: Bool, size: CGFloat, tint: Color? = nil, accent: Color? = nil, insetFill: Color = .black.opacity(0.86), header: CGSize? = nil, stationSize: CGFloat? = nil, bundle: Bundle = .main) {
        self.prefectureCode = prefectureCode
        self.isRecorded = isRecorded
        self.header = header
        self.isStationHeader = stationSize != nil
        self.tint = tint
        self.accent = accent
        self.insetFill = insetFill
        self.bundle = bundle
        let outline = TravelOutline.load(
            prefectureCode: prefectureCode, municipalityCode: municipalityCode, bundle: bundle
        )
        self.outline = outline
        // 県は枠からはみ出しても、市の縁と小さな街の点は枠内に置く。離島の別枠は右下に固定。
        if let header, let outline, !outline.inset {
            let bounds = outline.path(side: 1).boundingRect
            let margin: CGFloat = 6
            // 駅名標は左の正方形に現在地を置き、右の余白には県だけを延ばす。
            let width = stationSize == nil ? header.width : header.height
            let side = min(stationSize ?? size, (width - 2 * margin) / max(bounds.width, 0.01),
                           (header.height - 2 * margin) / max(bounds.height, 0.01))
            self.size = side
            // 小さな街は丸印、それ以外は市区町村の輪郭の中心を表示枠の中央に置く。
            let usesDot = min(bounds.width, bounds.height) * side < 5
            let x = usesDot ? outline.marker[0] / 1000 : bounds.midX
            let y = usesDot ? outline.marker[1] / 1000 : bounds.midY
            headerOffset = CGSize(width: width / 2 - x * side,
                                  height: header.height / 2 - y * side)
        } else {
            headerOffset = header.map { CGSize(width: $0.width - size, height: $0.height - size) } ?? .zero
            self.size = size
        }
    }

    @ViewBuilder
    private var prefecture: some View {
        let image = Image("TravelShape" + prefectureCode, bundle: bundle)
            .resizable()
            .foregroundStyle(tint ?? (colorScheme == .dark ? Color.mint : Color(red: 0, green: 0.48, blue: 0.40)))
            .frame(width: size, height: size)
        if let header {
            // 県を動かした分だけマスクを逆にずらし、表示枠を基準に県だけをぼかす。
            image.opacity(0.62).mask(alignment: .topLeading) {
                Group {
                    if isStationHeader {
                        LinearGradient(colors: [.white, .clear],
                                       startPoint: UnitPoint(x: 0.60, y: 0.5), endPoint: .trailing)
                    } else {
                        EllipticalGradient(colors: [.white, .clear], startRadiusFraction: 0.275, endRadiusFraction: 0.5)
                    }
                }
                    .frame(width: header.width, height: header.height)
                    .offset(x: -headerOffset.width, y: -headerOffset.height)
            }
        } else {
            image
        }
    }

    var body: some View {
        prefecture
            .overlay(alignment: .bottomTrailing) {
                if let outline {
                    if outline.inset {
                        // 県の枠外にある島は、位置を偽らず別枠に拡大する。
                        highlighted(outline, side: size * 0.35)
                            .padding(size * 0.035)
                            .background(insetFill, in: RoundedRectangle(cornerRadius: size * 0.08))
                    } else {
                        highlighted(outline, side: size)
                    }
                }
            }
            .privacySensitive()
    }

    private func highlighted(_ shape: TravelOutline, side: CGFloat) -> some View {
        let path = shape.path(side: side)
        let accent = isRecorded ? (accent ?? Color(red: 1, green: 0.55, blue: 0.04)) : Color.white
        let edge = isRecorded ? Color.white : Color(red: 0.04, green: 0.23, blue: 0.25)
        let border = min(1.4, max(0.8, side * 0.018))
        return ZStack(alignment: .topLeading) {
            path.stroke(edge, style: StrokeStyle(lineWidth: border * 2, lineJoin: .round))
            path.fill(accent, style: FillStyle(eoFill: true))
            if !shape.inset && min(path.boundingRect.width, path.boundingRect.height) < 5 {
                let diameter = min(8, max(4, side * 0.11))
                Circle()
                    .fill(accent)
                    .overlay(Circle().stroke(edge, lineWidth: border))
                    .frame(width: diameter, height: diameter)
                    .position(x: shape.marker[0] * side / 1000, y: shape.marker[1] * side / 1000)
            }
        }
        .frame(width: side, height: side)
        .animation(.easeInOut(duration: 0.4), value: isRecorded)
    }
}

/// 「よりみち」デザインの地図。県をはみ出させて大きく描き、今いる街を枠の中央に置く。
struct TravelTownMap: View {
    private let prefectureCode: String
    private let municipalityCode: String
    private let isRecorded: Bool
    private let night: Bool
    private let size: CGSize
    private let side: CGFloat
    private let bundle: Bundle
    private let outline: TravelOutline?

    init(prefectureCode: String, municipalityCode: String, isRecorded: Bool, night: Bool,
         size: CGSize, side: CGFloat, bundle: Bundle = .main) {
        self.prefectureCode = prefectureCode
        self.municipalityCode = municipalityCode
        self.isRecorded = isRecorded
        self.night = night
        self.size = size
        self.bundle = bundle
        let outline = TravelOutline.load(prefectureCode: prefectureCode, municipalityCode: municipalityCode, bundle: bundle)
        self.outline = outline
        // 広い街は枠に収まる大きさまで県ごと縮める。
        if let bounds = outline?.path(side: 1).boundingRect, outline?.inset == false {
            self.side = min(side, (size.width - 16) / max(bounds.width, 0.01), (size.height - 16) / max(bounds.height, 0.01))
        } else {
            self.side = side
        }
    }

    var body: some View {
        Group {
            if prefectureCode.isEmpty {
                Image(systemName: "location.magnifyingglass")
                    .font(.system(size: size.width * 0.32, weight: .bold))
                    .foregroundStyle(TravelPalette.teal)
            } else if let outline, !outline.inset {
                town(outline)
            } else {
                // 県の枠外にある島は、位置を偽らず別枠に拡大する従来の描き方を使う。
                let fitted = min(size.width, size.height) - 16
                if outline == nil {
                    prefecture(side: fitted)
                } else {
                    TravelHighlight(prefectureCode: prefectureCode, municipalityCode: municipalityCode, isRecorded: isRecorded,
                                    size: fitted, tint: land, accent: accent,
                                    insetFill: night ? TravelPalette.night : .white, bundle: bundle)
                }
            }
        }
        .frame(width: size.width, height: size.height)
        .background(night ? TravelPalette.nightSea : TravelPalette.sea)
        .clipped()
        .privacySensitive()
    }

    private var land: Color { night ? TravelPalette.nightLand : TravelPalette.land }
    private var accent: Color {
        guard isRecorded else { return .white }
        return night ? TravelPalette.yellow : TravelPalette.visited
    }
    private var edge: Color {
        if isRecorded { return night ? TravelPalette.night : .white }
        return night ? TravelPalette.lilac : TravelPalette.teal
    }

    private func prefecture(side: CGFloat) -> some View {
        Image("TravelShape" + prefectureCode, bundle: bundle)
            .resizable()
            .foregroundStyle(land)
            .frame(width: side, height: side)
    }

    private func town(_ outline: TravelOutline) -> some View {
        let path = outline.path(side: side)
        let bounds = path.boundingRect
        let small = min(bounds.width, bounds.height) < 9
        let center = small
            ? CGPoint(x: outline.marker[0] * side / 1000, y: outline.marker[1] * side / 1000)
            : CGPoint(x: bounds.midX, y: bounds.midY)
        // 小さな形を点線にすると輪郭が読めないため、十分な大きさがあるときだけ使う。
        let dash: [CGFloat] = !isRecorded && min(bounds.width, bounds.height) > 22 ? [4, 3] : []
        return ZStack(alignment: .topLeading) {
            prefecture(side: side)
            path.fill(accent, style: FillStyle(eoFill: true))
            path.stroke(edge, style: StrokeStyle(lineWidth: 1.6, lineJoin: .round, dash: dash))
            if small {
                Circle()
                    .fill(accent)
                    .overlay(Circle().stroke(edge, lineWidth: 2))
                    .frame(width: 12, height: 12)
                    .position(center)
            }
        }
        .frame(width: side, height: side, alignment: .topLeading)
        .offset(x: side / 2 - center.x, y: side / 2 - center.y)
        .animation(.easeInOut(duration: 0.4), value: isRecorded)
    }
}

private struct TravelOutline: Decodable {
    let inset: Bool
    let marker: [CGFloat]
    let rings: [[CGFloat]]

    static func load(prefectureCode: String, municipalityCode: String, bundle: Bundle) -> TravelOutline? {
        guard prefectureCode.count == 2, municipalityCode.count == 5,
              municipalityCode.hasPrefix(prefectureCode) else { return nil }
        do {
            let name = "TravelHighlight" + prefectureCode
            guard let url = bundle.url(forResource: name, withExtension: "json", subdirectory: "Highlights")
                    ?? bundle.url(forResource: name, withExtension: "json")
            else { throw CocoaError(.fileNoSuchFile) }
            let data = try Data(contentsOf: url, options: .mappedIfSafe)
            let entries = try JSONDecoder().decode([String: TravelOutline].self, from: data)
            guard let entry = entries[municipalityCode], entry.marker.count == 2 else { return nil }
            return entry
        } catch {
            Logger(subsystem: "com.wakasugi.yorimichi", category: "TravelWidget")
                .error("市区町村の形を読み込めませんでした: \(String(describing: error), privacy: .private)")
            return nil
        }
    }

    func path(side: CGFloat) -> Path {
        var path = Path()
        for ring in rings where ring.count >= 6 && ring.count.isMultiple(of: 2) {
            path.move(to: CGPoint(x: ring[0] * side / 1000, y: ring[1] * side / 1000))
            for index in stride(from: 2, to: ring.count, by: 2) {
                path.addLine(to: CGPoint(x: ring[index] * side / 1000, y: ring[index + 1] * side / 1000))
            }
            path.closeSubpath()
        }
        return path
    }
}
