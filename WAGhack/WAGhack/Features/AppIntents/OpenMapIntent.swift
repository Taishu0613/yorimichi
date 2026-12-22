import AppIntents
import Foundation
import Observation

/// Siriやショートカットから、開いている設定や記録を閉じて地図に戻す合図。
@MainActor @Observable
final class MapOpener {
    private(set) var requests = 0

    func open() { requests += 1 }
}

struct OpenMapIntent: AppIntent {
    static let title: LocalizedStringResource = "地図を開く"
    static let description = IntentDescription("よりみちを開いて、記録した街の地図を表示します。")
    static let authenticationPolicy: IntentAuthenticationPolicy = .requiresAuthentication
    static let supportedModes: IntentModes = .foreground(.immediate)
    @Dependency private var opener: MapOpener

    @MainActor
    func perform() async throws -> some IntentResult {
        opener.open()
        return .result()
    }
}
