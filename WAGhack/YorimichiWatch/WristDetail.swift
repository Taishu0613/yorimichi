import Foundation
import SwiftUI
import os

struct WristDetail: View {
    let town: WristTown
    let live: Bool
    @AppStorage("watch.borderHaptics") private var haptics = true
    @AppStorage("watch.travelMotion") private var motion = true
    @Environment(\.accessibilityReduceMotion) private var reduced
    @Environment(\.scenePhase) private var phase
    @State private var event = WristJourney.Event.none
    @State private var sequence = 0
    @State private var settings = false

    private var travelling: Bool { town.facts?.trip != nil }
    private var animate: Bool { travelling && motion && !reduced && phase == .active }

    var body: some View {
        ScrollViewReader { scroll in
            ScrollView {
                VStack(alignment: .leading, spacing: 13) {
                    overview.id("top")
                    if let info = town.facts, town.isRecorded {
                        history(info)
                    }
                    if !town.highlight.isEmpty {
                        reading("みどころ", symbol: "sparkles", tint: .mint, text: town.highlight)
                    }
                    if let legend = town.legend, !legend.isEmpty {
                        reading("怪奇・都市伝説", symbol: "moon.stars.fill", tint: .orange, text: legend)
                    }
                    if let spots = town.facts?.spots, !spots.isEmpty {
                        destinations(spots)
                    }
                    Text("更新 \(town.updatedAt, format: .dateTime.month().day().hour().minute())")
                        .font(.caption2).foregroundStyle(.secondary)
                    Button { settings = true } label: {
                        Label("旅行モードの設定", systemImage: "gearshape")
                            .font(.caption2)
                    }
                    .sheet(isPresented: $settings) {
                        ScrollView {
                            Toggle("街の演出", isOn: $motion)
                            Toggle("県境で振動", isOn: $haptics)
                            Text("旅行中、よりみちの現在地画面を開いている間に県が変わると振動します。")
                                .font(.caption2).foregroundStyle(.secondary)
                        }
                    }
                }
                .padding(.horizontal, 4)
                .padding(.bottom, 8)
            }
            .privacySensitive()
            .onChange(of: town) { old, next in
                if old.code != next.code { scroll.scrollTo("top", anchor: .top) }
                guard animate, live, old.facts?.trip == next.facts?.trip else { event = .none; return }
                let change = WristJourney(from: old, to: next, now: .now)
                guard change.event != .none else { return }
                event = change.event
                sequence += 1
            }
            .task(id: sequence) {
                guard event != .none else { return }
                do { try await Task.sleep(for: .seconds(2)) } catch { return }
                event = .none
            }
        }
    }

    private var overview: some View {
        VStack(spacing: 4) {
            WristMap(town: town, animate: animate, event: animate ? event : .none)
            Text(town.municipality)
                .font(.headline.bold())
                .multilineTextAlignment(.center)
                .minimumScaleFactor(0.72)
                .lineLimit(2)
                .contentTransition(animate ? .opacity : .identity)
                .animation(animate ? .easeOut(duration: 0.28) : nil, value: town.code)
            if let info = town.facts {
                HStack {
                    Text("県内踏破率")
                    Spacer(minLength: 2)
                    Text(info.fraction, format: .percent.precision(.fractionLength(1)))
                        .monospacedDigit().bold().foregroundStyle(.mint)
                }
                .font(.caption2).lineLimit(1).minimumScaleFactor(0.7)
                ProgressView(value: info.fraction)
                    .progressViewStyle(.linear).tint(.mint)
                    .animation(animate ? .easeOut(duration: 0.5) : nil, value: info.fraction)
                    .accessibilityLabel("県内踏破率")
            }
        }
        .frame(maxWidth: .infinity)
    }

    private func history(_ facts: WristFacts) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Label("初訪問日", systemImage: "calendar").foregroundStyle(.mint)
            if let date = facts.firstVisit {
                Text(date, format: .dateTime.year().month().day())
            } else {
                Text("不明（以前の記録）").foregroundStyle(.secondary)
            }
            if let count = facts.visits {
                Text("訪問回数  \(count)回" + (facts.firstVisit == nil ? "以上" : ""))
            }
        }.font(.footnote)
    }

    private func destinations(_ spots: [WristFacts.Spot]) -> some View {
        VStack(alignment: .leading, spacing: 9) {
            Label("この街でできること", systemImage: "mappin.and.ellipse")
                .font(.caption.bold()).foregroundStyle(.mint)
                .accessibilityAddTraits(.isHeader)
            ForEach(spots.indices, id: \.self) { index in
                let spot = spots[index]
                VStack(alignment: .leading, spacing: 2) {
                    Text(spot.action ?? spot.name).font(.footnote.bold())
                    if spot.action != nil { Text(spot.name).font(.caption2).foregroundStyle(.secondary) }
                }
            }
        }
    }

    private func reading(_ title: String, symbol: String, tint: Color, text: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Label(title, systemImage: symbol)
                .font(.caption.bold()).foregroundStyle(tint)
                .accessibilityAddTraits(.isHeader)
            Text(text).font(.body).lineSpacing(2).fixedSize(horizontal: false, vertical: true)
        }
    }
}

private struct WristMap: View {
    let town: WristTown
    let animate: Bool
    let event: WristJourney.Event
    @State private var outline: WristOutline?
    @State private var loadedCode = ""
    @State private var enlarged = false
    @Environment(\.accessibilityReduceMotion) private var reduced
    private var ink: Color { town.isRecorded ? .orange : .white }
    private var expanded: Bool { enlarged && loadedCode == town.code }

    var body: some View {
        Button {
            withAnimation(reduced ? nil : .easeOut(duration: 0.2)) { enlarged.toggle() }
        } label: {
            HStack(spacing: 4) {
                ZStack {
                    if expanded, let outline {
                        outline.fittedPath(side: 90).fill(ink, style: FillStyle(eoFill: true))
                    } else {
                        Image("TravelShape" + town.prefectureCode).resizable().foregroundStyle(.mint)
                            .id(town.prefectureCode).transition(.opacity)
                        if let outline, loadedCode == town.code { marker(outline) }
                    }
                }
                .frame(width: 90, height: 90)
                .scaleEffect(event == .discovered || event == .recorded ? 0.76 : 0.68)
                .frame(width: 65, height: 65)
                .animation(animate ? .easeInOut(duration: 0.3) : nil, value: event)
                .animation(animate ? .easeInOut(duration: 0.28) : nil, value: town.prefectureCode)
                .animation(animate ? .easeInOut(duration: 0.48) : nil, value: town.isRecorded)
                VStack(alignment: .leading, spacing: 3) {
                    if town.facts?.trip != nil {
                        Label("旅行中", systemImage: "suitcase.fill").font(.system(size: 11, weight: .bold))
                            .foregroundStyle(.mint)
                    }
                    HStack(spacing: 3) {
                        Text(town.prefecture).font(.footnote.bold())
                        Image(systemName: expanded ? "minus.magnifyingglass" : "plus.magnifyingglass")
                            .font(.system(size: 10)).foregroundStyle(.secondary)
                    }
                    Label(event == .recorded ? "初訪問！" : (town.isRecorded ? "記録済み" : "未記録"),
                          systemImage: event == .recorded ? "sparkles" : (town.isRecorded ? "checkmark.circle.fill" : "circle"))
                        .foregroundStyle(town.isRecorded ? Color.orange : Color.white)
                        .font(.caption2.bold())
                }
                .lineLimit(1).minimumScaleFactor(0.65)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(.horizontal, 4)
            .padding(.vertical, 3)
            .background(.mint.opacity(0.13), in: RoundedRectangle(cornerRadius: 18))
        }
        .buttonStyle(.plain)
        .disabled(loadedCode != town.code || outline == nil)
        .accessibilityLabel(Text((expanded ? town.municipality : town.prefecture) + "の形、" + (town.isRecorded ? "記録済み" : "未記録")))
        .accessibilityHint(Text(expanded ? "県の形に戻す" : "街の形を拡大"))
        .task(id: town.code) {
            enlarged = false
            let result = await WristOutline.load(prefecture: town.prefectureCode, code: town.code)
            guard !Task.isCancelled else { return }
            withAnimation(animate ? .easeOut(duration: 0.25) : nil) {
                outline = result
                loadedCode = town.code
            }
        }
    }
    @ViewBuilder
    private func marker(_ outline: WristOutline) -> some View {
        if outline.inset {
            // 県のアイコンで省略した島は地図上に重ねず、小窓で示す。
            outline.fittedPath(side: 26)
                .fill(ink, style: FillStyle(eoFill: true))
                .frame(width: 26, height: 26)
                .padding(2)
                .background(.black, in: RoundedRectangle(cornerRadius: 7))
        } else {
            let path = outline.path.applying(CGAffineTransform(scaleX: 0.09, y: 0.09))
            ZStack {
                path.stroke(town.isRecorded ? Color.white : Color.black, style: StrokeStyle(lineWidth: 2, lineJoin: .round))
                path.fill(ink, style: FillStyle(eoFill: true))
                if min(path.boundingRect.width, path.boundingRect.height) < 6 {
                    Circle()
                        .fill(ink)
                        .overlay(Circle().stroke(town.isRecorded ? Color.white : Color.black, lineWidth: 1.5))
                        .frame(width: 8, height: 8)
                        .position(x: outline.marker[0] * 0.09, y: outline.marker[1] * 0.09)
                }
            }
            .frame(width: 90, height: 90)
        }
    }
}

private nonisolated struct WristOutline: Decodable, Sendable {
    let marker: [CGFloat]
    let rings: [[CGFloat]]
    var detailed: [[CGFloat]]?
    let inset: Bool

    @concurrent
    static func load(prefecture: String, code: String) async -> Self? {
        guard prefecture.count == 2, code.count == 5, code.hasPrefix(prefecture) else { return nil }
        do {
            guard let url = Bundle.main.url(forResource: "TravelHighlight" + prefecture, withExtension: "json", subdirectory: "Highlights")
            else { throw CocoaError(.fileNoSuchFile) }
            let data = try Data(contentsOf: url, options: .mappedIfSafe)
            let entries = try JSONDecoder().decode([String: Self].self, from: data)
            guard var entry = entries[code], entry.marker.count == 2, !entry.path.isEmpty else { return nil }
            if let detail = Bundle.main.url(forResource: "WristShape" + prefecture, withExtension: "json"),
               let bytes = try? Data(contentsOf: detail, options: .mappedIfSafe) {
                entry.detailed = try? JSONDecoder().decode([String: [[CGFloat]]].self, from: bytes)[code]
            }
            return entry
        } catch {
            Logger(subsystem: "com.wakasugi.yorimichi", category: "WatchMap")
                .error("街の形を読み込めませんでした: \(String(describing: error), privacy: .private)")
            return nil
        }
    }

    // scripts/shapes.py が県画像と共通の 0〜1000 座標で書き出す。
    var path: Path { polygon(rings) }

    private func polygon(_ rings: [[CGFloat]]) -> Path {
        var result = Path()
        for ring in rings where ring.count >= 6 && ring.count.isMultiple(of: 2) {
            result.move(to: CGPoint(x: ring[0], y: ring[1]))
            for index in stride(from: 2, to: ring.count, by: 2) {
                result.addLine(to: CGPoint(x: ring[index], y: ring[index + 1]))
            }
            result.closeSubpath()
        }
        return result
    }

    func fittedPath(side: CGFloat) -> Path {
        let shape = polygon(detailed ?? rings)
        let bounds = shape.boundingRect
        let scale = side * 0.93 / max(bounds.width, bounds.height, 1)
        return shape.applying(CGAffineTransform(translationX: side / 2, y: side / 2)
            .scaledBy(x: scale, y: scale)
            .translatedBy(x: -bounds.midX, y: -bounds.midY))
    }
}
