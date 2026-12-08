import Observation
import StoreKit
import SwiftUI

/// App Storeの星評価を、アプリ内で1回だけお願いするためのゲート。
///
/// 少し使ってもらった後(記録した市区町村が5つになった後)の、初訪問のお祝いを閉じた落ち着いた時に
/// 「今後の開発のために星投稿お願いします！」を出し、「星をつける」を押したらOS標準の評価ダイアログを呼ぶ。
/// 星そのものを独自の画面で集めることはしない(App Reviewガイドライン5.6.1)。
/// 一度出したら、どちらを選んでも二度と出さない。標準のダイアログはOSが表示回数を絞るため、
/// 押しても出ないことがある(TestFlightでは必ず出ない)。
@MainActor
@Observable
final class ReviewRequestGate {
    /// 記録した市区町村がこの数以上になったらお願いする(「4個を超えたあたり」)。
    static let minimumVisitedMunicipalityCount = 5
    static let askedKey = "reviewRequest.asked"

    private(set) var isPresented = false
    private let userDefaults: UserDefaults

    init(userDefaults: UserDefaults = .standard) {
        self.userDefaults = userDefaults
    }

    /// まだお願いしておらず、記録した市区町村が十分あるか。
    static func shouldAsk(visitedMunicipalityCount: Int, alreadyAsked: Bool) -> Bool {
        !alreadyAsked && visitedMunicipalityCount >= minimumVisitedMunicipalityCount
    }

    /// 初訪問のお祝いを閉じたときに呼ぶ。条件を満たしていればお願いを出し、出した時点で「お願い済み」にする
    /// (アプリを閉じるなどで答えずに終わっても、繰り返さない)。
    func firstVisitCelebrationDidFinish(visitedMunicipalityCount: Int) {
        guard Self.shouldAsk(
            visitedMunicipalityCount: visitedMunicipalityCount,
            alreadyAsked: userDefaults.bool(forKey: Self.askedKey)
        ) else { return }
        userDefaults.set(true, forKey: Self.askedKey)
        isPresented = true
    }

    func dismiss() {
        isPresented = false
    }
}

private struct ReviewRequestAlertModifier: ViewModifier {
    @Bindable var gate: ReviewRequestGate
    @Environment(\.requestReview) private var requestReview

    func body(content: Content) -> some View {
        content.alert(
            "今後の開発のために星投稿お願いします！",
            isPresented: Binding(get: { gate.isPresented }, set: { if !$0 { gate.dismiss() } })
        ) {
            Button("星をつける") {
                gate.dismiss()
                // アラートが閉じきる前に呼ぶと標準のダイアログが出ないことがあるため、少し待つ。
                Task { @MainActor in
                    try? await Task.sleep(for: .milliseconds(400))
                    requestReview()
                }
            }
            Button("今はしない", role: .cancel) {
                gate.dismiss()
            }
        }
    }
}

extension View {
    /// 星評価のお願い(`ReviewRequestGate`)を出す。
    func reviewRequestAlert(_ gate: ReviewRequestGate) -> some View {
        modifier(ReviewRequestAlertModifier(gate: gate))
    }
}
