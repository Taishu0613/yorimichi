import SwiftUI
import UIKit

/// 標識は現在地ラベルに重ね、表示中も地図のカメラや操作ボタンを動かさない。
struct MapTripBadge: View {
    let place: TravelAttributes.ContentState
    let travel: TravelModeStore
    let open: (String) -> Void
    @Environment(\.scenePhase) private var phase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private struct Sign: Identifiable {
        let id = UUID()
        let code: String
        let kind: TripArrivals.Kind?
        var saved = false
    }

    @State private var sign: Sign?
    @State private var showingPrevious = false
    private var outgoing: TravelAttributes.ContentState? {
        guard showingPrevious, travel.arrival?.code == sign?.code else { return nil }
        return travel.arrival?.previous
    }
    @State private var filling = false
    @State private var stale = false

    private var title: String {
        guard place.guide != nil else { return "現在地を確認中" }
        let name = place.prefecture + place.municipality
        return stale ? "現在地を確認中（\(name)）" : name
    }

    var body: some View {
        MapCurrentLocationBadge(name: title, isRecorded: place.guide?.isRecorded ?? true) {
            if let code = place.guide?.code { open(code) }
        }
        .disabled(place.guide == nil)
        .opacity(sign == nil ? 1 : 0)
        .accessibilityHidden(sign != nil)
        .frame(maxWidth: .infinity)
        .overlay(alignment: .top) {
            if let sign, let guide = place.guide, sign.code == guide.code {
                Button { open(guide.code) } label: {
                    ZStack {
                        if let outgoing {
                            board(outgoing, recorded: outgoing.guide?.isRecorded == true)
                                .transition(townTransition)
                        } else {
                            board(place, recorded: guide.isRecorded && !filling,
                                  border: sign.kind == .prefecture, saved: sign.saved)
                                .transition(townTransition)
                        }
                    }
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("TripRoadSign")
                .allowsHitTesting(outgoing == nil)
                .accessibilityHint("街の情報を開きます")
                .transition(reduceMotion ? .opacity : .asymmetric(
                    insertion: .opacity.combined(with: .offset(y: 10)).combined(with: .scale(scale: 0.94)),
                    removal: .opacity
                ))
            }
        }
        .animation(reduceMotion || sign == nil ? .easeOut(duration: 0.18) : .spring(duration: 0.36, bounce: 0.16), value: sign != nil)
        .onChange(of: place.guide) { old, new in
            guard phase == .active, let new else { dismiss(); return }
            if old?.code != new.code {
                if sign?.code != new.code { dismiss() }
                if travel.takeDepartureSign() { present() }
            } else if old?.isRecorded == false, new.isRecorded, travel.confirmedCode == new.code {
                if outgoing != nil {
                    // 県境の2拍目を取り消さず、同じ標識のまま記録色へ切り替える。
                    sign?.saved = true
                } else {
                    present(saved: true)
                }
            }
        }
        .onChange(of: travel.arrival?.id) { _, _ in
            guard let arrival = travel.arrival, arrival.code == place.guide?.code,
                  travel.confirmedCode == arrival.code else { return }
            present(arrival: arrival)
        }
        .onChange(of: travel.signRequest) { _, request in
            if request != nil { present() }
        }
        .task(id: sign?.id) {
            guard let sign, phase == .active else { return }
            do {
                if let kind = sign.kind {
                    let impact = UIImpactFeedbackGenerator(style: .light)
                    impact.impactOccurred()
                    try await Task.sleep(for: .milliseconds(145))
                    if kind == .prefecture { impact.impactOccurred() }
                    filling = self.sign?.saved == true
                    withAnimation(.easeInOut(duration: 0.32)) { showingPrevious = false }
                    if filling {
                        try await Task.sleep(for: .milliseconds(120))
                        filling = false
                    }
                } else if sign.saved {
                    try await Task.sleep(for: .milliseconds(90))
                    filling = false
                }
                try await Task.sleep(for: .seconds(3))
                dismiss()
            } catch { return } // 新しい街、終了、バックグラウンド移行で中断。
        }
        .task(id: place.updatedAt) {
            let delay = place.updatedAt.addingTimeInterval(300).timeIntervalSinceNow
            stale = delay <= 0
            if delay > 0 { try? await Task.sleep(for: .seconds(delay)) }
            if !Task.isCancelled { stale = true }
        }
        .onChange(of: phase, initial: true) { _, next in
            if next != .active { dismiss() }
            else if travel.takeDepartureSign() { present() }
        }
    }

    private var townTransition: AnyTransition {
        reduceMotion ? .opacity : .push(from: .trailing)
    }

    private func present(arrival: TripCue? = nil, saved: Bool = false) {
        guard phase == .active, let code = place.guide?.code else { return }
        showingPrevious = arrival != nil
        filling = saved
        sign = Sign(code: code, kind: arrival?.kind, saved: saved)
    }

    private func dismiss() {
        sign = nil
        showingPrevious = false
        filling = false
    }

    @ViewBuilder
    private func board(_ state: TravelAttributes.ContentState, recorded: Bool,
                       border: Bool = false, saved: Bool = false) -> some View {
        VStack(spacing: 2) {
            if border || saved {
                Label(border ? state.prefecture + "に入りました" : "この街を記録しました",
                      systemImage: border ? "signpost.right.fill" : "checkmark.circle.fill")
                    .font(.subheadline.bold())
                    .foregroundStyle(ribbon(state).ink)
                    .padding(.horizontal, 14).padding(.vertical, 6)
                    .background(ribbon(state).fill, in: Capsule())
            }
            switch place.signStyle {
            case .yorimichi: TripTownSign(place: state, recorded: recorded, stale: stale)
            case .road: TripRoadSign(place: state, recorded: recorded, stale: stale)
            case .station: TripStationSign(place: state, recorded: recorded, stale: stale)
            }
        }
    }

    private func ribbon(_ state: TravelAttributes.ContentState) -> (fill: Color, ink: Color) {
        switch place.signStyle {
        case .yorimichi: (TravelPalette.yellow, TravelPalette.ink)
        case .road: (Color(red: 0, green: 0.35, blue: 0.26), .white)
        case .station: (state.stationRegion.color, state.stationRegion.ink)
        }
    }
}

/// ロック画面の「よりみち」デザインと同じ地図と街名。
private struct TripTownSign: View {
    let place: TravelAttributes.ContentState
    let recorded: Bool
    let stale: Bool

    var body: some View {
        HStack(spacing: 12) {
            TravelTownMap(prefectureCode: place.prefectureCode, municipalityCode: place.guide?.code ?? "",
                          isRecorded: recorded, night: false, size: CGSize(width: 72, height: 76), side: 120)
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 8) {
                    Text(place.prefecture).font(.caption.weight(.bold)).foregroundStyle(TravelPalette.muted)
                    TravelRecordPill(isRecorded: recorded)
                }
                TravelTownName(name: place.municipality, font: .title2.weight(.black),
                               marker: recorded ? TravelPalette.yellow : TravelPalette.marker)
                    .padding(.leading, -4)
                if stale { Text("現在地を確認中").font(.caption) }
            }
        }
        .fixedSize(horizontal: false, vertical: true)
        .foregroundStyle(TravelPalette.ink)
        .padding(8).padding(.trailing, 10)
        .background(.white, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay { RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(TravelPalette.visited.opacity(0.35), lineWidth: 1.5) }
        .shadow(color: .black.opacity(0.22), radius: 5, y: 3)
        .padding(.top, 4)
    }
}

private struct TripRoadSign: View {
    let place: TravelAttributes.ContentState
    let recorded: Bool
    let stale: Bool

    var body: some View {
        HStack(spacing: 13) {
            TravelHighlight(prefectureCode: place.prefectureCode, municipalityCode: place.guide?.code ?? "",
                            isRecorded: recorded, size: 48, tint: .mint)
                .accessibilityHidden(true)
            Rectangle().fill(.white.opacity(0.7)).frame(width: 1, height: 44)
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 9) {
                    Text(place.prefecture)
                    Label(recorded ? "記録済み" : "はじめての街", systemImage: recorded ? "checkmark.circle.fill" : "sparkles")
                    .lineLimit(1).minimumScaleFactor(0.72)
                    .accessibilityLabel(recorded ? "記録済み" : "はじめての街、未記録")
                }
                .font(.caption.weight(.semibold))
                Text(place.municipality)
                    .font(.title2.weight(.heavy)).lineLimit(2).minimumScaleFactor(0.7)
                if stale { Text("現在地を確認中").font(.caption) }
            }
        }
        .fixedSize(horizontal: false, vertical: true)
        .foregroundStyle(.white)
        .padding(.horizontal, 19).padding(.vertical, 12)
        .background(Color(red: 0, green: 0.35, blue: 0.26), in: RoundedRectangle(cornerRadius: 12))
        .overlay { RoundedRectangle(cornerRadius: 9).strokeBorder(.white, lineWidth: 2).padding(4) }
        .shadow(color: .black.opacity(0.22), radius: 5, y: 3)
        .padding(.top, 4)
    }
}

/// 見本と地図の駅名標に共通の帯。進行先の街は推測しない。
nonisolated struct StationStripe: Shape {
    func path(in rect: CGRect) -> Path {
        let shoulder = rect.maxX - min(rect.width / 4, rect.height)
        return Path { path in
            path.move(to: CGPoint(x: rect.minX, y: rect.minY))
            path.addLine(to: CGPoint(x: shoulder, y: rect.minY))
            path.addLine(to: CGPoint(x: rect.maxX, y: rect.midY))
            path.addLine(to: CGPoint(x: shoulder, y: rect.maxY))
            path.addLine(to: CGPoint(x: rect.minX, y: rect.maxY))
            path.closeSubpath()
        }
    }
}

private struct TripStationSign: View {
    let place: TravelAttributes.ContentState
    let recorded: Bool
    let stale: Bool

    var body: some View {
        VStack(spacing: 3) {
            Text(place.municipality)
                .font(.title2.weight(.heavy)).lineLimit(2).minimumScaleFactor(0.7)
            if let roman = place.townRoman {
                Text(roman).font(.caption.weight(.medium)).lineLimit(1).minimumScaleFactor(0.7)
            }
            StationStripe().fill(place.stationRegion.color)
                .frame(height: place.previousTown == nil ? 9 : 20)
                .overlay(alignment: .leading) {
                    if let previous = place.previousTown {
                        Label(previous, systemImage: "arrow.left")
                            .accessibilityLabel("ひとつ前の街、" + previous)
                            .font(.caption2.bold()).lineLimit(1).minimumScaleFactor(0.7)
                            .foregroundStyle(place.stationRegion.ink)
                            .padding(.leading, 8).padding(.trailing, 22)
                    }
                }
                .padding(.vertical, 2)
            HStack {
                TravelHighlight(prefectureCode: place.prefectureCode, municipalityCode: place.guide?.code ?? "",
                                isRecorded: recorded, size: 32, tint: place.stationRegion.color)
                    .accessibilityHidden(true)
                Text(place.prefecture)
                Spacer(minLength: 4)
                Label(recorded ? "記録済み" : "はじめての街", systemImage: recorded ? "checkmark.circle.fill" : "sparkles")
                    .lineLimit(1).minimumScaleFactor(0.72)
                    .accessibilityLabel(recorded ? "記録済み" : "はじめての街、未記録")
            }
            .font(.caption.weight(.semibold))
            if stale { Text("現在地を確認中").font(.caption) }
        }
        .foregroundStyle(.black)
        .frame(maxWidth: 220)
        .fixedSize(horizontal: false, vertical: true)
        .padding(.horizontal, 14).padding(.vertical, 10)
        .background(.white, in: RoundedRectangle(cornerRadius: 9))
        .overlay { RoundedRectangle(cornerRadius: 9).strokeBorder(.black.opacity(0.75), lineWidth: 2) }
        .shadow(color: .black.opacity(0.22), radius: 5, y: 3)
        .padding(.top, 4)
    }
}
