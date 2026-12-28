import Observation
import StoreKit
import SwiftUI

/// うれしい区切り(初訪問のお祝い・バッジの知らせ・シェアを終えた後)に続く、地図での短い休止中だけ評価を依頼する。
///
/// 依頼はAppleの標準の確認(`requestReview`)だけで、独自の前置きは出さない(1.8.1で決めた)。
/// 1.8.4までは5つ目の市区町村のお祝いの後に一生で1回だけだったが、断った・見送った人にもう一度機会を出すため、
/// 1.8.5から次のとおりにした。
/// - 5つ以上の市区町村を記録していること(使い込んでから聞く)。
/// - 前回の依頼から2週間以上あいていること(Appleの指針「少なくとも1〜2週間あける」)。
///   実際に表示するかはOSが決め、評価済みの人には出さず、表示も1年に3回までに抑えられる。
/// - 区切りが来たときに地図が落ち着いていること。お祝い・バッジの後に別の画面へ進んだら、次の区切りまで待つ。
///   シェアはシートの上で終わるので、シートを閉じて地図へ戻るまで少し(`shareMomentLifetime`)だけ待つ。
@MainActor
@Observable
final class ReviewRequestGate {
    // 星だけでも評価できるよう、レビュー記入フォームに直行せず商品ページを開く。
    static let ratingURL = ShareCardContent.appStoreURL
    /// 1.8.4までの「依頼した」の記録。日時が無いので、1.8.5で初めて開いた時を前回の依頼として数え始める。
    private static let legacyAskedKey = "reviewRequest.asked"
    private static let lastAskedAtKey = "reviewRequest.lastAskedAt"
    static let minimumMunicipalityCount = 5
    static let minimumInterval: TimeInterval = 14 * 24 * 60 * 60
    static let shareMomentLifetime: TimeInterval = 5 * 60

    /// 評価を聞いてよい、うれしい区切り。
    enum Moment {
        /// 初訪問のお祝いを閉じた。
        case firstVisit
        /// バッジ獲得の知らせを閉じた(または表示が終わった)。
        case badge
        /// 共有シートでシェアし終えた。
        case share
    }

    private let userDefaults: UserDefaults
    private(set) var isPending = false
    @ObservationIgnored private var pendingMoment: Moment?
    @ObservationIgnored private var pendingSince: Date?

    init(userDefaults: UserDefaults = .standard, now: Date = .now) {
        self.userDefaults = userDefaults
        if userDefaults.object(forKey: Self.lastAskedAtKey) == nil, userDefaults.bool(forKey: Self.legacyAskedKey) {
            userDefaults.set(now, forKey: Self.lastAskedAtKey)
        }
    }

    func momentDidFinish(_ moment: Moment, visitedMunicipalityCount: Int, now: Date = .now) {
        guard !isPending, visitedMunicipalityCount >= Self.minimumMunicipalityCount else { return }
        if let lastAskedAt = userDefaults.object(forKey: Self.lastAskedAtKey) as? Date,
           now.timeIntervalSince(lastAskedAt) < Self.minimumInterval {
            return
        }
        isPending = true
        pendingMoment = moment
        pendingSince = now
    }

    enum Phase {
        case idle, cancel, waiting, ready
    }

    func phase(isAvailable: Bool, hasAnnouncement: Bool, now: Date = .now) -> Phase {
        guard isPending else { return .idle }
        let waitsForCalm = pendingMoment == .share
            && pendingSince.map { now.timeIntervalSince($0) < Self.shareMomentLifetime } ?? false
        guard isAvailable else { return waitsForCalm ? .waiting : .cancel }
        if pendingMoment == .share, !waitsForCalm { return .cancel }
        return hasAnnouncement ? .waiting : .ready
    }

    func cancel() {
        isPending = false
        pendingMoment = nil
        pendingSince = nil
    }

    func requestIfPending(now: Date = .now, _ request: () -> Void) {
        guard isPending, !Task.isCancelled else { return }
        cancel()
        // 表示・投稿の有無は取得できないので、標準APIを呼んだ日時だけを記録する。
        request()
        userDefaults.set(now, forKey: Self.lastAskedAtKey)
        userDefaults.set(true, forKey: Self.legacyAskedKey)
    }
}

private struct ReviewRequestModifier: ViewModifier {
    let gate: ReviewRequestGate
    let isAvailable: Bool
    let hasAnnouncement: Bool
    @Environment(\.requestReview) private var requestReview
    @Environment(\.scenePhase) private var scenePhase

    private var phase: ReviewRequestGate.Phase {
        gate.phase(isAvailable: isAvailable && scenePhase == .active, hasAnnouncement: hasAnnouncement)
    }

    func body(content: Content) -> some View {
        content.task(id: phase) {
            switch phase {
            case .idle, .waiting:
                return
            case .cancel:
                gate.cancel()
            case .ready:
                // お祝いが閉じきるまで待つ。設定を開くなどして状態が変わればSwiftUIが待機を取り消す。
                do {
                    try await Task.sleep(for: .milliseconds(400))
                } catch {
                    return
                }
                gate.requestIfPending { requestReview() }
            }
        }
    }
}

extension View {
    func reviewRequest(_ gate: ReviewRequestGate, isAvailable: Bool, hasAnnouncement: Bool) -> some View {
        modifier(ReviewRequestModifier(gate: gate, isAvailable: isAvailable, hasAnnouncement: hasAnnouncement))
    }
}
