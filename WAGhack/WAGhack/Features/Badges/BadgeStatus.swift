import Foundation

/// 画面に出すバッジ1種類の状態。今の進み具合(`BadgeProgress`)と、保存済みの獲得記録(`BadgeAchievement`)を合わせたもの。
/// 表示の文言はここで決め、画面は判定や文言の組み立てを個別に持たない。
struct BadgeStatus: Identifiable {
    let progress: BadgeProgress
    let achievement: BadgeAchievement?

    var id: BadgeID { definition.id }
    var definition: BadgeDefinition { progress.definition }
    var isAvailable: Bool { definition.isAvailable }
    var currentValue: Int { progress.value ?? 0 }

    /// 獲得した段階の数。記録を消して進み具合が下がっても、一度獲得した段階は保つ。
    var earnedTierCount: Int {
        max(progress.reachedTierCount, achievement?.tierCount ?? 0)
    }

    var isEarned: Bool { earnedTierCount > 0 }
    var isComplete: Bool { earnedTierCount >= definition.tiers.count }

    /// 段階式のバッジで獲得したランク。段階の無いバッジ・未獲得はnil。
    var rank: BadgeRank? {
        definition.isTiered ? BadgeRank(earnedTierCount: earnedTierCount) : nil
    }

    /// 次に目指す閾値。準備中・コンプリート済みはnil。
    var nextThreshold: Int? {
        guard isAvailable, !isComplete else { return nil }
        return definition.tiers[earnedTierCount]
    }

    var remaining: Int? {
        nextThreshold.map { max($0 - currentValue, 0) }
    }

    /// 次の閾値までの割合。コンプリート済みは1。
    var fractionToNext: Double {
        guard let nextThreshold, nextThreshold > 0 else { return isComplete ? 1 : 0 }
        return min(Double(currentValue) / Double(nextThreshold), 1)
    }

    /// 「7 / 10区」のような進み具合。
    var progressText: String? {
        guard definition.showsProgressCount, let nextThreshold else { return nil }
        return "\(currentValue) / \(nextThreshold)\(definition.unit)"
    }

    /// 一覧のスタンプの下に添える一言。色だけに頼らず、文字でも獲得済みかどうかを伝える。
    var shortStatusText: String {
        guard isAvailable else { return "準備中" }
        if isComplete { return definition.isTiered ? "コンプリート" : "獲得済み" }
        if let rank { return rank.name }
        return progressText ?? "未獲得"
    }

    /// 詳細画面の、今どうなっていて次に何をすればよいかを1文で伝える見出し。
    var headline: String {
        guard isAvailable else { return "このバッジは準備中です" }
        if isComplete {
            return definition.isTiered ? "コンプリート！すべてのランクを達成しました" : "獲得済み！"
        }
        guard let remaining else { return "" }
        if currentValue == 0, !isEarned, definition.id == .firstStep {
            return "最初の街を訪れてみよう"
        }
        switch definition.criterion {
        case .sameNameGroups:
            if let group = partialGroup {
                return "\(group.name)をもう1つ訪れよう"
            }
        case .themeSpots:
            let rest = progress.themeSpots.filter { !$0.item.isVisited }.map(\.label)
            if !rest.isEmpty {
                return "残り：" + rest.joined(separator: "・")
            }
        case .nearbyMunicipalities:
            let cluster = progress.nearbyCluster
            let targetCount = definition.tiers.last ?? 3
            if cluster.count >= 2, cluster.count < targetCount {
                let names = cluster.map(\.name).joined(separator: "と")
                return "\(names)の近くで、もう\(targetCount - cluster.count)つの街を記録しよう"
            }
            return "\(targetCount)つの街がぎゅっと集まる場所へ行こう"
        case .hiddenGestureLevel:
            switch earnedTierCount {
            case 0: return "地図の街を長押しして、浮かせてみよう"
            case 1: return "県を浮かせたまま、市区町村まで降りてみよう"
            default: return "県から政令指定都市を通って、区まで降りてみよう"
            }
        default:
            break
        }
        if let nextRank = BadgeRank(earnedTierCount: earnedTierCount + 1), definition.isTiered {
            return "あと\(remaining)\(definition.unit)で\(nextRank.name)"
        }
        return "あと\(remaining)\(definition.unit)で獲得"
    }

    /// 詳細の「地図で探す」の行き先と文言。まだ訪れていない対象を地図で探せるバッジだけが持つ。
    var mapTarget: (focus: BadgeMapFocus, title: String)? {
        guard isAvailable, !isComplete else { return nil }
        if case .themeSpots = definition.criterion,
           let next = progress.themeSpots.first(where: { !$0.item.isVisited }) {
            return (.municipality(code: next.item.code, prefectureCode: next.item.prefectureCode), "\(next.label)を地図で探す")
        }
        if case .nearbyMunicipalities = definition.criterion, let area = progress.nearbyArea {
            return (.area(area), "記録した場所のまわりを地図で見る")
        }
        if let area = definition.mapArea {
            return (.area(area), "地図で未訪問の\(definition.unit)を探す")
        }
        switch definition.criterion {
        case .municipalitiesInOnePrefecture:
            guard let top = progress.prefectureCounts.first else { return nil }
            return (.prefecture(code: top.code), "地図で\(top.name)を探検する")
        case .visitedAreas:
            guard let area = progress.groups.first(where: { !$0.isSatisfied })?.area else { return nil }
            return (.area(area), "地図で\(area.name)を探す")
        case .sameNameGroups:
            guard let next = partialGroup?.items.first(where: { !$0.isVisited }) else { return nil }
            return (
                .municipality(code: next.code, prefectureCode: next.prefectureCode),
                "地図で\(next.prefectureName)の\(next.name)を探す"
            )
        default:
            return nil
        }
    }

    /// 1つだけ訪れていて、まだ条件を満たしていないまとまり(ふたごのまちの片方だけ訪れた組)。
    private var partialGroup: BadgeChecklistGroup? {
        progress.groups.first { !$0.isSatisfied && $0.visitedCount > 0 }
    }

    /// 「次のよりみち」で、あと少し(1〜2)で次の目標に届くとみなすか。
    /// - 操作の段で判定するバッジ(かくし技、みっけ！)は「あと1段」に意味が無いので含めない(一言も出せないため)。
    /// - 1つの地域にまとまったバッジ(山手線の区、制覇など)は、まだ1つも訪れていなければ含めない。最初の段が1区だと、
    ///   遠くに住む人にもずっと「あと1区」と出てしまうため。今いる都道府県なら、次の順位(今いる都道府県)で選ばれる。
    var isNearNextGoal: Bool {
        guard definition.showsProgressCount, let remaining, remaining <= 2 else { return false }
        if definition.mapArea != nil, currentValue == 0 { return false }
        return true
    }

    /// 旅の記録の入口カードに出す、もうすぐ届く目標の一言(「あと1種類で『数字の旅人』がブロンズ！」)。
    var nearGoalText: String? {
        guard definition.showsProgressCount, let remaining else { return nil }
        var goal = "を獲得"
        if definition.isTiered, let nextRank = BadgeRank(earnedTierCount: earnedTierCount + 1) {
            goal = "が\(nextRank.name)"
        }
        return "あと\(remaining)\(definition.unit)で「\(definition.name)」\(goal)！"
    }

    /// 図鑑の「集めた」に出す獲得日。今のランクに上がった日(段階の無いバッジは獲得した日)。
    var achievedDateShortText: String {
        guard let date = achievement?.tierAchievedAt ?? achievement?.achievedAt else { return "これまでの旅で" }
        return date.formatted(.dateTime.year().month().day())
    }

    /// 記録すると次の段階へ進める候補だけを残す。既に訪れた都市や集めた数字は含めない。
    private var remainingTargets: [BadgeChecklistItem] {
        let groups = progress.groups.filter {
            guard !$0.isSatisfied else { return false }
            if case .sameNameGroups = definition.criterion { return $0.visitedCount > 0 }
            return true
        }
        let numerals = progress.numerals.filter { !$0.isCollected }
        let items = progress.checklist + groups.flatMap(\.items)
            + numerals.flatMap(\.items) + progress.themeSpots.map(\.item)
        return items.filter { !$0.isVisited && !$0.prefectureName.isEmpty }
    }

    var unvisitedTargetPrefectureCodes: Set<String> {
        var codes = Set(remainingTargets.map(\.prefectureCode))
        if case .municipalitiesInOnePrefecture = definition.criterion, let top = progress.prefectureCounts.first {
            codes.insert(top.code)
        }
        return codes
    }

    func recommendationText(currentPrefectureCode: String?) -> String {
        guard let remaining else { return headline }
        let targets = remainingTargets
        if case .visitedTargets = definition.criterion, remaining == 1,
           targets.count == 1, let town = targets.first {
            return "あと1\(definition.unit)！ 残りは\(town.name)です"
        }
        if let local = targets.first(where: { $0.prefectureCode == currentPrefectureCode }) {
            switch definition.criterion {
            case .sameNameGroups: return "\(local.prefectureName)の\(local.name)で1組完成"
            case .visitedAreas: return "\(local.name)を訪ねよう。残りは\(remaining)\(definition.unit)"
            case .numeralCollection: return "\(local.name)で新しい数字を集めよう"
            case .visitedTargets: return "あと\(remaining)\(definition.unit)。次は\(local.name)へ"
            default: break
            }
        }
        if case .municipalitiesInOnePrefecture = definition.criterion,
           let top = progress.prefectureCounts.first {
            return "\(top.name)であと\(remaining)\(definition.unit)"
        }
        return headline
    }

    /// 読み上げ用の状態。「獲得済み・シルバー」「未獲得・7 / 10区」のように、見た目の印影を言葉にする。
    var accessibilityStatus: String {
        guard isAvailable else { return "準備中" }
        var parts: [String] = [isEarned ? "獲得済み" : "未獲得"]
        if let rank { parts.append(rank.name) }
        if isComplete, definition.isTiered { parts.append("コンプリート") }
        if let progressText { parts.append(progressText) }
        return parts.joined(separator: "、")
    }
}

extension [BadgeStatus] {
    var earnedCount: Int { filter(\.isEarned).count }

    /// ここ数日で獲得した(ランクが上がった)バッジのうち、いちばん新しいもの。
    /// 自動で記録した時など、獲得の知らせを見逃しても旅の記録から気づけるようにするため。
    func recentlyEarned(now: Date = .now) -> BadgeStatus? {
        let recentLimit = now.addingTimeInterval(-3 * 24 * 60 * 60)
        return compactMap { status -> (BadgeStatus, Date)? in
            guard let date = status.achievement?.tierAchievedAt, date >= recentLimit else { return nil }
            return (status, date)
        }
        .max { $0.1 < $1.1 }?.0
    }

    /// 現在の県で進められる目標を優先。同じ優先度は達成率、定義順で決める。
    func recommendations(currentPrefectureCode: String?, limit: Int = 3) -> [BadgeStatus] {
        func priority(_ status: BadgeStatus) -> Int {
            if status.id == .firstStep { return 0 }
            if let currentPrefectureCode, status.unvisitedTargetPrefectureCodes.contains(currentPrefectureCode) {
                if status.isNearNextGoal { return 1 }
                if status.definition.mapArea != nil || status.currentValue > 0 { return 2 }
                // 全国に候補が多い未着手の数字などは、すぐ達成できる目標の後にする。
                return 4
            }
            if status.isNearNextGoal { return 3 }
            return 5
        }
        let ranked = filter { $0.nextThreshold != nil }.enumerated().map { index, status in
            (key: (priority(status), -status.fractionToNext, index), status: status)
        }
        return ranked.sorted { $0.key < $1.key }.prefix(Swift.max(0, limit)).map(\.status)
    }
}
