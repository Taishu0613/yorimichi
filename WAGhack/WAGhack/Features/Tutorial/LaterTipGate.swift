import Foundation
import Observation

/// 少し慣れてきた頃に、地図の上へふわっと出す操作の案内(2.0、ユーザーの要望)。
///
/// 最初のチュートリアルでは操作を説明しない(使ううちに気づける体験にする、2026-11-03の方針)。ただ、地図の長押しと
/// 上へのスワイプは気づかないまま使い続ける人がいるので、記録に慣れた頃に1つずつだけ見せる。
/// - 出すのは、アプリを開いた日が`minimumOpenDays`日目以降で、市区町村を`minimumMunicipalityCount`つ以上記録してから。
/// - 1日に出すのは1つだけ。同じ案内は`maximumShowCount`回まで(日を変えて)出し、閉じるか操作したらもう出さない。
/// - 長押しの先(押し続けて県→市→区へ降りる)は、かくし技、みっけ！のバッジの楽しみなので案内しない。
@MainActor
@Observable
final class LaterTipGate {
    enum Tip: String, CaseIterable {
        /// 地図を長押しすると、街が浮かぶ。
        case liftArea
        /// 浮かせたまま上へスワイプすると、その街の詳細が開く。
        case swipeUp

        var title: String {
            switch self {
            case .liftArea: "地図を長押ししてみよう"
            case .swipeUp: "浮かせたまま、上へスッと"
            }
        }

        var message: String {
            switch self {
            case .liftArea: "指の下の街が、ふわっと浮かびます"
            case .swipeUp: "その街のみどころや都市伝説が開きます"
            }
        }
    }

    static let minimumOpenDays = 2
    static let minimumMunicipalityCount = 3
    static let maximumShowCount = 2
    /// 地図が落ち着いてから出すまでの間。開いた直後や操作の直後に出て、邪魔に見えないようにする。
    static let entranceDelay: Duration = .seconds(1.2)
    /// 自分で消えるまでの時間。読み上げを使っている時は消さない。
    static let displayDuration: Duration = .seconds(7)

    private static let openDayCountKey = "laterTips.openDayCount"
    private static let lastOpenDayKey = "laterTips.lastOpenDay"
    private static let lastShownDayKey = "laterTips.lastShownDay"
    private static func showCountKey(_ tip: Tip) -> String { "laterTips.\(tip.rawValue).showCount" }
    private static func doneKey(_ tip: Tip) -> String { "laterTips.\(tip.rawValue).done" }
    /// 確認用。起動引数`-laterTips.force liftArea`などで、条件を飛ばしてその案内を出す。
    private static let forceKey = "laterTips.force"

    private let userDefaults: UserDefaults
    private let calendar: Calendar
    /// 今出している案内。nilなら出していない。
    private(set) var shown: Tip?
    /// 確認用の起動引数で出した案内は、起動中に1回だけにする(起動引数の値は消せないので覚えておく)。
    @ObservationIgnored private var hasShownForced = false

    init(userDefaults: UserDefaults = .standard, calendar: Calendar = .current) {
        self.userDefaults = userDefaults
        self.calendar = calendar
    }

    /// アプリを前面で開いたときに呼ぶ。同じ日なら何度呼んでも1日として数える。
    func noteAppOpened(now: Date = .now) {
        let day = dayString(now)
        guard userDefaults.string(forKey: Self.lastOpenDayKey) != day else { return }
        userDefaults.set(day, forKey: Self.lastOpenDayKey)
        userDefaults.set(userDefaults.integer(forKey: Self.openDayCountKey) + 1, forKey: Self.openDayCountKey)
    }

    /// 今出してよい案内。条件を満たさなければnil。
    func nextTip(visitedMunicipalityCount: Int, hiddenGestureLevel: Int, now: Date = .now) -> Tip? {
        if let forced = userDefaults.string(forKey: Self.forceKey).flatMap(Tip.init(rawValue:)) {
            return hasShownForced ? nil : forced
        }
        guard visitedMunicipalityCount >= Self.minimumMunicipalityCount,
              userDefaults.integer(forKey: Self.openDayCountKey) >= Self.minimumOpenDays,
              userDefaults.string(forKey: Self.lastShownDayKey) != dayString(now) else { return nil }
        return Tip.allCases.first { tip in
            !isDone(tip) && userDefaults.integer(forKey: Self.showCountKey(tip)) < Self.maximumShowCount
                && isUseful(tip, hiddenGestureLevel: hiddenGestureLevel)
        }
    }

    func show(_ tip: Tip, now: Date = .now) {
        shown = tip
        if userDefaults.string(forKey: Self.forceKey) != nil {
            hasShownForced = true
            return
        }
        userDefaults.set(dayString(now), forKey: Self.lastShownDayKey)
        userDefaults.set(userDefaults.integer(forKey: Self.showCountKey(tip)) + 1, forKey: Self.showCountKey(tip))
    }

    /// 時間がたって消えた。また別の日に出せる。
    func hide() {
        shown = nil
    }

    /// ×で閉じた、または案内した操作をした。もう出さない。
    func markDone(_ tip: Tip) {
        userDefaults.set(true, forKey: Self.doneKey(tip))
        if shown == tip { shown = nil }
    }

    private func isDone(_ tip: Tip) -> Bool {
        userDefaults.bool(forKey: Self.doneKey(tip))
    }

    /// 自分で見つけた操作は案内しない。上へのスワイプは浮かせたことがある人にだけ出す(順番に1つずつ)。
    private func isUseful(_ tip: Tip, hiddenGestureLevel: Int) -> Bool {
        switch tip {
        case .liftArea: hiddenGestureLevel == 0
        case .swipeUp: hiddenGestureLevel > 0
        }
    }

    private func dayString(_ date: Date) -> String {
        let parts = calendar.dateComponents([.year, .month, .day], from: date)
        return "\(parts.year ?? 0)-\(parts.month ?? 0)-\(parts.day ?? 0)"
    }
}
