import AppIntents
import Foundation

/// LiveActivityIntent はアプリのプロセスで実行される。表示の更新は測位と同じ所有者に依頼する。
@MainActor
final class TravelLegendAction {
    let toggle: @MainActor (String, String) async -> Void

    init(toggle: @escaping @MainActor (String, String) async -> Void) {
        self.toggle = toggle
    }
}

struct TravelLegendIntent: LiveActivityIntent {
    static let title: LocalizedStringResource = "旅行モードの都市伝説を切り替える"
    static let isDiscoverable = false

    @Dependency private var action: TravelLegendAction
    @Parameter(title: "旅行") var tripID: String
    @Parameter(title: "市区町村") var code: String

    init() {}

    init(tripID: String, code: String) {
        self.tripID = tripID
        self.code = code
    }

    @MainActor
    func perform() async throws -> some IntentResult {
        await action.toggle(tripID, code)
        return .result()
    }
}
