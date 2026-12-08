import Observation
import StoreKit
import SwiftUI

/// App Storeの星評価を、アプリ内で1回だけお願いするためのゲート。
///
/// 少し使ってもらった後(記録した市区町村が5つになった後)の、初訪問のお祝いを閉じた落ち着いた時に、
/// OS標準の評価ダイアログ(`requestReview`)を直接出す。独自の文言は挟まない(Appleの推奨に合わせる)。
/// 一度出したら二度と出さない。標準のダイアログはOSが表示回数を絞るため、呼んでも出ないことがある
/// (TestFlightでは必ず出ない)。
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

    /// 初訪問のお祝いを閉じたときに呼ぶ。条件を満たしていれば評価ダイアログを出し、その時点で「お願い済み」にする。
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

private struct ReviewRequestModifier: ViewModifier {
    let gate: ReviewRequestGate
    @Environment(\.requestReview) private var requestReview

    func body(content: Content) -> some View {
        content.onChange(of: gate.isPresented) { _, isPresented in
            guard isPresented else { return }
            Task { @MainActor in
                // お祝いシートが閉じきる前に呼ぶと標準のダイアログが出ないことがあるため、一呼吸置く。
                try? await Task.sleep(for: .milliseconds(400))
                requestReview()
                gate.dismiss()
            }
        }
    }
}

extension View {
    /// 星評価のお願い(`ReviewRequestGate`)として、OS標準の評価ダイアログを出す。
    func reviewRequest(_ gate: ReviewRequestGate) -> some View {
        modifier(ReviewRequestModifier(gate: gate))
    }
}
