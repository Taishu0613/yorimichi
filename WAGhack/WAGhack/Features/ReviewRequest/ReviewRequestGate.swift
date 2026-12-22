import Observation
import StoreKit
import SwiftUI

/// 初訪問のお祝いに続く、地図での短い休止中だけ評価を依頼する。
@MainActor
@Observable
final class ReviewRequestGate {
    // 星だけでも評価できるよう、レビュー記入フォームに直行せず商品ページを開く。
    static let ratingURL = ShareCardContent.appStoreURL
    private static let askedKey = "reviewRequest.asked"
    private let userDefaults: UserDefaults
    private(set) var isPending = false

    init(userDefaults: UserDefaults = .standard) {
        self.userDefaults = userDefaults
    }

    func firstVisitCelebrationDidFinish(visitedMunicipalityCount: Int) {
        isPending = visitedMunicipalityCount >= 5 && !userDefaults.bool(forKey: Self.askedKey)
    }

    enum Phase {
        case idle, cancel, waiting, ready
    }

    func phase(isAvailable: Bool, hasAnnouncement: Bool) -> Phase {
        guard isPending else { return .idle }
        guard isAvailable else { return .cancel }
        return hasAnnouncement ? .waiting : .ready
    }

    func cancel() {
        isPending = false
    }

    func requestIfPending(_ request: () -> Void) {
        guard isPending, !Task.isCancelled else { return }
        isPending = false
        // 表示・投稿の有無は取得できないので、標準APIを呼んだことだけを記録する。
        request()
        userDefaults.set(true, forKey: Self.askedKey)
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
