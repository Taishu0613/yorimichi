import SwiftUI

struct RecordSummary: View {
    let summary: ExplorationSummary
    let japan: SilhouetteMap?
    @State private var showRules = false
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let count = summary.prefectureProgress
        VStack(spacing: 10) {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 5) {
                    Button { showRules = true } label: {
                        Label("訪れた都道府県", systemImage: "info.circle")
                            .font(.subheadline.bold())
                    }
                    .buttonStyle(.plain)
                    .accessibilityHint("集計方法を表示します")
                    HStack(alignment: .firstTextBaseline) {
                        Text("\(count.visited) / \(count.total)")
                            .font(.system(.title, design: .rounded, weight: .heavy))
                        Spacer(minLength: 4)
                        Text(count.percentageText).font(.subheadline.bold())
                    }
                    .monospacedDigit()
                    .lineLimit(1)
                    .minimumScaleFactor(0.65)
                    PopProgressBar(fraction: count.fraction)
                    Text(count.nextGoalText(unit: "都道府県")).font(.caption).foregroundStyle(Pop.muted)
                }
                if !typeSize.isAccessibilitySize {
                    Group {
                        if let japan {
                            SilhouetteMapView(map: japan, visitedCodes: Set(summary.visitedPrefectures.map(\.code)))
                        } else { Color.clear }
                    }
                    .frame(width: 96, height: 96)
                }
            }
            Divider()
            ViewThatFits(in: .horizontal) {
                HStack { counts }
                VStack(alignment: .leading) { counts }.frame(maxWidth: .infinity, alignment: .leading)
            }
            .font(.footnote.weight(.semibold))
        }
        .padding(14)
        .popCard(shadow: Pop.yellow.opacity(0.7))
        .alert("記録の数え方", isPresented: $showRules) {
            Button("閉じる", role: .cancel) {}
        } message: {
            Text("都道府県を記録するか、1つでも市区町村を訪れると制覇としてカウントします。政令指定都市は区単位で数え、区を1つ訪れると市も訪問済みになります。")
        }
    }

    @ViewBuilder private var counts: some View {
        let town = summary.progress
        let city = summary.designatedCityProgress
        Text("市区町村  \(town.visited) / \(town.total)")
        Spacer(minLength: 0)
        Text("政令指定都市  \(city.visited) / \(city.total)")
    }
}

struct RecordPrefectureRow: View {
    let area: PrefectureExploration
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let count = area.progress
        HStack(spacing: 10) {
            if !typeSize.isAccessibilitySize {
                // 全国図から切り取ると小さな県の半島や湾が消える。県ごとに正規化した旅行モードのSVGを共用する。
                Image("TravelShape" + area.code)
                    .resizable().scaledToFit()
                    .foregroundStyle(.teal)
                    .frame(width: 36, height: 34)
                    .accessibilityHidden(true)
                Text(area.name).font(.subheadline.bold()).frame(width: 76, alignment: .leading)
            }
            VStack(alignment: .leading, spacing: 4) {
                if typeSize.isAccessibilitySize { Text(area.name).bold() }
                Text("\(count.visited) / \(count.total) 市区町村").font(.caption).foregroundStyle(Pop.muted)
                ProgressView(value: count.fraction).tint(Pop.theme)
            }
            Text(count.percentageText).font(.subheadline.bold()).monospacedDigit().fixedSize()
            Image(systemName: "chevron.right").font(.caption.bold()).foregroundStyle(.secondary)
        }
        .frame(minHeight: 56)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}
