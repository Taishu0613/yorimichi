import Foundation
import Observation

@MainActor
@Observable
final class TutorialGate {
    private static let lastSeenVersionKey = "tutorial.lastSeenVersion"

    private(set) var isPresented: Bool
    private let userDefaults: UserDefaults

    init(userDefaults: UserDefaults = .standard) {
        self.userDefaults = userDefaults
        // 旧版で一度でも読んだ人は更新時に再表示しない。位置情報の要求が先に走らないよう初期描画前に決める。
        isPresented = userDefaults.string(forKey: Self.lastSeenVersionKey) == nil
    }

    func markSeen() {
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String
        userDefaults.set(version ?? "seen", forKey: Self.lastSeenVersionKey)
        isPresented = false
    }
}
