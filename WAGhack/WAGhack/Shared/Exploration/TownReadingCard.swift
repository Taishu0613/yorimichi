import SwiftUI

/// 図鑑の読みもの。みどころと怪奇・都市伝説を1枚で切り替え、都市伝説では面を夜色にする。
/// 切り替えの形はロック画面(`TravelTownCard`)とそろえる。
struct TownReadingCard: View {
    let highlights: String
    /// 語れる都市伝説がない街ではnil。切り替えを出さず、みどころだけにする。
    let legend: String?

    @State private var showsLegend: Bool
    @State private var isExpanded: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// 閉じているときに見せる行数。スポットの下にも内容が続くので、最初は短く見せて全文は開いて読む。
    private static let collapsedLineLimit = 5
    /// これより短い文章は、閉じても数行に収まるので「続きを読む」を出さない。
    /// 実際に行が切れるかを測るほどの精度は要らないため、文字数で決める。
    private static let collapsibleLength = 110

    init(highlights: String, legend: String?, opensLegend: Bool = false) {
        self.highlights = highlights
        self.legend = legend
        let startsWithLegend = legend != nil && (opensLegend || highlights.isEmpty)
        _showsLegend = State(initialValue: startsWithLegend)
        // ロック画面の続きを読みに来た人には、最初から全文を見せる。
        _isExpanded = State(initialValue: startsWithLegend && opensLegend)
    }

    private var night: Bool { showsLegend && legend != nil }
    private var content: String { night ? legend ?? "" : highlights }
    private var ink: Color { night ? Pop.onNight : Pop.ink }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if legend != nil, !highlights.isEmpty {
                HStack(spacing: 0) {
                    segment("みどころ", symbol: "sparkles", legend: false)
                    segment("都市伝説", symbol: "moon.stars.fill", legend: true)
                }
                .padding(3)
                .background(night ? Color.white.opacity(0.12) : Pop.themeTint, in: Capsule())
            } else {
                MarkerHeading(night ? "怪奇・都市伝説" : "みどころ", size: 20,
                              marker: night ? Pop.legend : Pop.yellow, foreground: ink)
            }
            // 元の文章は書き換えず、行数だけを絞る。
            Text(content)
                .font(.body)
                .lineSpacing(6)
                .lineLimit(isCollapsible && !isExpanded ? Self.collapsedLineLimit : nil)
                .frame(maxWidth: .infinity, alignment: .topLeading)
                .textSelection(.enabled)
            if isCollapsible {
                Button {
                    isExpanded.toggle()
                } label: {
                    Label(isExpanded ? "閉じる" : "続きを読む", systemImage: isExpanded ? "chevron.up" : "chevron.down")
                        .font(.subheadline.weight(.bold))
                        .frame(minHeight: 32)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .foregroundStyle(ink)
        .padding(16)
        .popCard(fill: night ? Pop.night : Pop.card, shadow: night ? Pop.legend.opacity(0.6) : Pop.yellow.opacity(0.7))
        .accessibilityElement(children: .contain)
        .sensoryFeedback(.selection, trigger: showsLegend)
    }

    private var isCollapsible: Bool { content.count > Self.collapsibleLength }

    private func segment(_ title: String, symbol: String, legend: Bool) -> some View {
        let selected = showsLegend == legend
        return Button {
            withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.25)) { showsLegend = legend }
        } label: {
            Label(title, systemImage: symbol)
                .font(.subheadline.weight(.heavy))
                .foregroundStyle(selected ? (night ? Pop.night : .white) : (night ? Pop.onNight.opacity(0.75) : Pop.muted))
                .padding(.horizontal, 14)
                .frame(minHeight: 38)
                .background(selected ? (night ? TravelPalette.lilac : TravelPalette.teal) : .clear, in: Capsule())
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}
