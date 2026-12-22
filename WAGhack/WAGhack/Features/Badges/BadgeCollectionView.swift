import SwiftUI

/// ランクアップできるバッジは「めざす」と「集めた」の両方に含む。
enum BadgeCollectionTab: CaseIterable, Identifiable {
    case all
    /// まだ次の目標があるバッジ(未獲得・段階式の途中)。
    case aiming
    /// 獲得済みのバッジ(段階式は1つ目のランク以上)。
    case collected

    var id: Self { self }

    var title: String {
        switch self {
        case .all: "すべて"
        case .aiming: "めざす"
        case .collected: "集めた"
        }
    }
}

/// 旅の記録のタブと、獲得通知からの直接遷移で同じ図鑑を使う。
struct BadgeCollectionView: View {
    @Environment(BadgeStore.self) private var badgeStore: BadgeStore?
    @Environment(\.badgeCurrentPrefectureCode) private var currentPrefectureCode
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    private let embedded: Bool
    @State private var tab: BadgeCollectionTab
    /// 絞り込み中のカテゴリ。nilは「すべて」。
    @State private var category: BadgeCategory?

    init(embedded: Bool = false, initialTab: BadgeCollectionTab = .all, initialCategory: BadgeCategory? = nil) {
        self.embedded = embedded
        _tab = State(initialValue: initialTab)
        _category = State(initialValue: initialCategory)
    }

    private var statuses: [BadgeStatus] { badgeStore?.statuses ?? [] }

    /// 基本は3列。文字を大きくしている時は名前が切れないよう2列にする。
    private var columns: [GridItem] {
        let count = dynamicTypeSize.isAccessibilitySize ? 2 : 3
        return Array(repeating: GridItem(.flexible(), spacing: 12, alignment: .top), count: count)
    }

    /// バッジが1つ以上あるカテゴリだけを絞り込みの候補にする。
    private var availableCategories: [BadgeCategory] {
        BadgeCategory.allCases.filter { category in BadgeCatalog.all.contains { $0.category == category } }
    }

    private var visibleStatuses: [BadgeStatus] {
        statuses.filter { status in
            let matchesTab = switch tab {
            case .all: true
            case .aiming: status.nextThreshold != nil
            case .collected: status.isEarned
            }
            return matchesTab && (category == nil || status.definition.category == category)
        }
    }

    var body: some View {
        if embedded {
            collection
        } else {
            collection
                .navigationTitle("バッジ図鑑")
                .navigationBarTitleDisplayMode(.inline)
        }
    }

    private var collection: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 12) {
                if !embedded {
                    Text("獲得したバッジ　\(statuses.earnedCount) / \(BadgeCatalog.all.count)")
                        .font(.headline)
                        .monospacedDigit()
                }
                if let first = statuses.recommendations(currentPrefectureCode: currentPrefectureCode, limit: 1).first {
                    PopSectionHeader(title: "次のよりみち")
                    featuredCard(first)
                }

                HStack(spacing: 8) {
                    Picker("表示", selection: $tab) {
                        ForEach(BadgeCollectionTab.allCases) { tab in
                            Text(tab.title).tag(tab)
                        }
                    }
                    .pickerStyle(.segmented)
                    Menu {
                        Picker("カテゴリ", selection: $category) {
                            Text("すべて").tag(nil as BadgeCategory?)
                            ForEach(availableCategories) { candidate in
                                Text(candidate.name).tag(Optional(candidate))
                            }
                        }
                    } label: {
                        Image(systemName: category == nil ? "line.3.horizontal.decrease.circle" : "line.3.horizontal.decrease.circle.fill")
                            .font(.title2)
                            .frame(width: 44, height: 44)
                    }
                    .accessibilityLabel("カテゴリ")
                    .accessibilityValue(category?.name ?? "すべて")
                }
                if let category {
                    Button {
                        self.category = nil
                    } label: {
                        Label(category.name, systemImage: "xmark.circle.fill")
                            .font(.subheadline.weight(.semibold))
                    }
                    .accessibilityHint("カテゴリの絞り込みを解除")
                }
                grid
                PopFootnote("数え方は旅の記録と同じです。政令指定都市は区ごと、東京23区はそれぞれ1つとして数えます。")
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
        }
        .background(Pop.paper.ignoresSafeArea())
    }

    private func featuredCard(_ status: BadgeStatus) -> some View {
        NavigationLink {
            BadgeDetailView(badgeID: status.id)
        } label: {
            HStack(spacing: 10) {
                if !dynamicTypeSize.isAccessibilitySize {
                    BadgeStampView(
                        definition: status.definition,
                        earnedTierCount: status.earnedTierCount,
                        progressFraction: status.fractionToNext,
                        size: 60
                    )
                }
                VStack(alignment: .leading, spacing: 4) {
                    Text(status.definition.name)
                        .font(.subheadline.weight(.heavy))
                    Text(status.recommendationText(currentPrefectureCode: currentPrefectureCode))
                        .font(.footnote.weight(.medium))
                        .fixedSize(horizontal: false, vertical: true)
                    PopProgressBar(fraction: status.fractionToNext)
                        .accessibilityLabel("進み具合")
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                Image(systemName: "chevron.right")
                    .font(.caption.bold())
                    .accessibilityHidden(true)
            }
            .padding(12)
            .foregroundStyle(Pop.ink)
            .background(Pop.themeTint, in: RoundedRectangle(cornerRadius: 20))
        }
        .buttonStyle(.plain)
    }

    @ViewBuilder
    private var grid: some View {
        if statuses.isEmpty {
            // 訪問記録の評価を待つ間も同じ枠を並べ、評価後にレイアウトが跳ねないようにする。
            LazyVGrid(columns: columns, spacing: 10) {
                ForEach(BadgeCatalog.all) { definition in
                    BadgeGridCell(definition: definition, status: nil)
                }
            }
        } else if visibleStatuses.isEmpty {
            emptyMessage
        } else {
            LazyVGrid(columns: columns, spacing: 10) {
                ForEach(visibleStatuses) { status in
                    NavigationLink {
                        BadgeDetailView(badgeID: status.id)
                    } label: {
                        BadgeGridCell(definition: status.definition, status: status, isNew: badgeStore?.isNew(status.id) == true, showsAchievedDate: tab == .collected)
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    private var emptyMessage: some View {
        let text = switch tab {
        case .all: "このカテゴリのバッジはありません。"
        case .aiming: "このカテゴリのバッジはすべて集めました！"
        case .collected: "まだ集めたバッジはありません。「めざす」から次の行き先を探してみよう。"
        }
        return Label(text, systemImage: tab == .aiming ? "checkmark.seal" : "sparkles")
            .font(.subheadline)
            .foregroundStyle(Pop.muted)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.vertical, 12)
    }
}

/// スタンプ帳の1枚。スタンプが主役で、名前と状態の一言を下に添える。
private struct BadgeGridCell: View {
    let definition: BadgeDefinition
    /// nilなら評価待ち(読み込み中)。
    let status: BadgeStatus?
    var isNew = false
    /// 「集めた」では、状態の代わりに獲得日を出して思い出を振り返れるようにする。
    var showsAchievedDate = false

    var body: some View {
        VStack(spacing: 6) {
            BadgeStampView(
                definition: definition,
                earnedTierCount: status?.earnedTierCount ?? 0,
                progressFraction: status?.fractionToNext ?? 0,
                size: 76
            )
            .overlay(alignment: .topTrailing) {
                if isNew {
                    Text("NEW")
                        .font(.caption2.weight(.black))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(Color(red: 0.77, green: 0.15, blue: 0.14), in: Capsule())
                        .offset(x: 5, y: -3)
                }
            }
            Text(definition.name)
                .font(.footnote.weight(.heavy))
                .foregroundStyle(Pop.ink)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
            statusLabel
            if showsAchievedDate, let status {
                Text(status.achievedDateShortText)
                    .font(.caption2)
                    .foregroundStyle(Pop.muted)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 6)
        .contentShape(Rectangle())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel((isNew ? "新着、" : "") + definition.name)
        .accessibilityValue(status?.accessibilityStatus ?? "読み込み中")
        .accessibilityAddTraits(status == nil ? [] : .isButton)
    }

    @ViewBuilder
    private var statusLabel: some View {
        if let status {
            if status.isEarned {
                Text(status.shortStatusText)
                    .font(.caption2.weight(.heavy))
                    .foregroundStyle(Pop.inkOnAccent)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 2)
                    // 差し色はモードによらず明るい色にして、上の文字を常に濃い色で読めるようにする(PopPillと同じ考え方)。
                    .background(status.rank?.ringColor.mix(with: .white, by: 0.5) ?? Pop.yellow, in: Capsule())
            } else {
                Text(status.shortStatusText)
                    .font(.caption2.weight(.bold))
                    .foregroundStyle(Pop.muted)
                    .monospacedDigit()
            }
        } else {
            Text("読み込み中")
                .font(.caption2)
                .redacted(reason: .placeholder)
        }
    }
}

#Preview {
    NavigationStack {
        BadgeCollectionView()
    }
}
