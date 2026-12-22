import Foundation
import Observation
import OSLog

/// バッジの状態を唯一持つ。持ち主は`MapScreen`で、訪問記録の集計(`ExplorationSummary`)が変わった時だけ`update`で評価し直す
/// (地図の再描画や位置の更新のたびには評価しない)。
///
/// 獲得記録はSwiftDataではなくUserDefaultsにJSONで保存する。保存するのは10件ほどの小さな値で訪問記録とのつながりも無く、
/// 訪問記録のストアにエンティティを足す(スキーマを変える)ほどの理由が無いため。訪問記録の正本はSwiftDataのまま変えない。
@MainActor
@Observable
final class BadgeStore {
    private static let ledgerKey = "badges.ledger"

    /// 地図の獲得バナーとは別に、図鑑でまだ詳細を見ていないバッジだけを記憶する。
    private static let newKey = "badges.unread"
    private var unread: Set<BadgeID>

    var hasNew: Bool { !unread.isEmpty }
    func isNew(_ id: BadgeID) -> Bool { unread.contains(id) }

    func markViewed(_ id: BadgeID) {
        guard unread.remove(id) != nil else { return }
        saveUnread()
    }

    private func saveUnread() {
        userDefaults.set(unread.map(\.rawValue).sorted(), forKey: Self.newKey)
    }

    /// 定義の順(コレクション帳の並び)。訪問記録を評価するまでは空。
    private(set) var statuses: [BadgeStatus] = []
    private(set) var pendingAnnouncement: BadgeAnnouncement?

    @ObservationIgnored private var ledger: BadgeLedger
    @ObservationIgnored private let userDefaults: UserDefaults
    @ObservationIgnored private let reconciler = BadgeAchievementReconciler()
    @ObservationIgnored private let logger = Logger(subsystem: "com.wakasugi.yorimichi", category: "Badges")

    init(userDefaults: UserDefaults = .standard) {
        self.userDefaults = userDefaults
        let saved = Self.loadLedger(from: userDefaults)
        ledger = saved
        // 旧版には未読の記録がない。既存の獲得分に一斉に印を付けない。
        let ids = userDefaults.stringArray(forKey: Self.newKey) ?? []
        unread = Set(ids.compactMap(BadgeID.init(rawValue:)).filter { saved.achievement(for: $0)?.tierAchievedAt != nil })
        pendingAnnouncement = reconciler.pendingAnnouncement(in: ledger)
    }

    var isLoaded: Bool { !statuses.isEmpty }

    func status(for id: BadgeID) -> BadgeStatus? {
        statuses.first { $0.id == id }
    }

    /// - Parameters:
    ///   - visitPoints: 記録した場所。距離で判定するバッジと、記録した日の表示に使う。
    ///   - completedShareCount: シェアし終えた回数(`ShareCompletionCounter`)。
    ///   - hiddenGestureLevel: 長押しの操作をどこまで見つけたか(`HiddenGestureProgress`、0〜3)。
    func update(
        summary: ExplorationSummary,
        visitPoints: [BadgeVisitPoint] = [],
        completedShareCount: Int = 0,
        hiddenGestureLevel: Int = 0,
        now: Date = .now
    ) {
        // マスタの読み込み前(対象の市区町村が0件)に評価すると、既存の記録があっても何も獲得していないように見え、
        // その時点で「はじめての評価」を済ませてしまう。マスタが揃うまでは評価しない。
        guard !summary.eligibleCodes.isEmpty else { return }
        let progresses = BadgeRuleEvaluator().evaluate(
            summary, visitPoints: visitPoints,
            completedShareCount: completedShareCount, hiddenGestureLevel: hiddenGestureLevel
        )
        let reconciled = reconciler.reconcile(ledger, with: progresses, now: now)
        if reconciled != ledger {
            // 初回評価で復元した過去の獲得は日時なし。新規獲得・昇格だけを通知する。
            let additions = BadgeID.allCases.filter { id in
                guard let next = reconciled.achievement(for: id), next.tierAchievedAt != nil else { return false }
                return next.tierCount > (ledger.achievement(for: id)?.tierCount ?? 0)
            }
            ledger = reconciled
            if !additions.isEmpty {
                unread.formUnion(additions)
                saveUnread()
            }
            save()
        }
        statuses = progresses.map { BadgeStatus(progress: $0, achievement: ledger.achievement(for: $0.definition.id)) }
        pendingAnnouncement = reconciler.pendingAnnouncement(in: ledger)
    }

    /// 知らせを見せ始めたら呼ぶ。見せた時点で済んだことにし、アプリを閉じても同じ知らせを繰り返さない。
    func markAnnounced(_ announcement: BadgeAnnouncement) {
        ledger = reconciler.markAnnounced(announcement, in: ledger)
        save()
        pendingAnnouncement = reconciler.pendingAnnouncement(in: ledger)
    }

    private func save() {
        do {
            userDefaults.set(try JSONEncoder().encode(ledger), forKey: Self.ledgerKey)
        } catch {
            // 獲得記録は訪問記録から求め直せる(日時と演出の済み・未済みだけが失われる)ので、画面には出さずログに残す。
            logger.error("バッジの獲得記録を保存できませんでした: \(error.localizedDescription)")
        }
    }

    private static func loadLedger(from userDefaults: UserDefaults) -> BadgeLedger {
        guard let data = userDefaults.data(forKey: ledgerKey) else { return BadgeLedger() }
        do {
            return try JSONDecoder().decode(BadgeLedger.self, from: data)
        } catch {
            // 読めない場合は空から始める。次の評価が「はじめての評価」になり、獲得は日時不明として取り戻される。
            Logger(subsystem: "com.wakasugi.yorimichi", category: "Badges")
                .error("バッジの獲得記録を読み込めませんでした: \(error.localizedDescription)")
            return BadgeLedger()
        }
    }
}
