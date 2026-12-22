import AppIntents
import Foundation
import SwiftData

struct VisitedMunicipalityCountIntent: AppIntent {
    static let title: LocalizedStringResource = "訪れた市区町村の数"
    static let description = IntentDescription("「旅の記録」にある全国の訪問済み市区町村数を返します。")
    static let authenticationPolicy: IntentAuthenticationPolicy = .requiresAuthentication

    @Dependency private var modelContainer: ModelContainer

    @MainActor
    func perform() async throws -> some IntentResult & ReturnsValue<Int> & ProvidesDialog {
        let count = try VisitQuery.read(from: modelContainer)
        let dialog: IntentDialog = count == 0
            ? "まだ市区町村の記録はありません。"
            : "これまでに記録した市区町村は\(count)件です。"
        return .result(value: count, dialog: dialog)
    }
}

struct YorimichiShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: CurrentTownIntent(),
            phrases: ["\(.applicationName)で今いる街を教えて", "\(.applicationName)で現在地を教えて"],
            shortTitle: "今いる街",
            systemImageName: "location"
        )
        AppShortcut(
            intent: TownHighlightIntent(),
            phrases: ["\(.applicationName)でこの街のみどころを教えて", "\(.applicationName)で今いる街のみどころを教えて"],
            shortTitle: "この街のみどころ",
            systemImageName: "sparkles"
        )
        AppShortcut(
            intent: TownLegendIntent(),
            phrases: ["\(.applicationName)でこの街の都市伝説を教えて", "\(.applicationName)で今いる街の都市伝説を教えて"],
            shortTitle: "この街の都市伝説",
            systemImageName: "moon.stars"
        )
        AppShortcut(
            intent: PrefectureProgressIntent(),
            phrases: ["\(.applicationName)で\(\.$prefecture)の踏破率を教えて", "\(.applicationName)で県内踏破率を教えて"],
            shortTitle: "県内踏破率",
            systemImageName: "chart.pie"
        )
        AppShortcut(
            intent: StartTripIntent(),
            phrases: ["\(.applicationName)で旅行モードを開始して"],
            shortTitle: "旅行モードを開始",
            systemImageName: "suitcase"
        )
        AppShortcut(
            intent: StopTripIntent(),
            phrases: ["\(.applicationName)で旅行モードを終了して"],
            shortTitle: "旅行モードを終了",
            systemImageName: "stop.circle"
        )
        AppShortcut(
            intent: VisitedMunicipalityCountIntent(),
            phrases: [
                "\(.applicationName)で訪れた市区町村の数を教えて",
                "\(.applicationName)で何か所記録した"
            ],
            shortTitle: "訪れた市区町村の数",
            systemImageName: "map.fill"
        )
        AppShortcut(
            intent: UnvisitedMunicipalitiesIntent(),
            phrases: [
                "\(.applicationName)で\(\.$prefecture)の未訪問の街を教えて",
                "\(.applicationName)で\(\.$prefecture)のまだ行っていない市区町村を教えて",
                "\(.applicationName)で未記録の市区町村を調べて"
            ],
            shortTitle: "未記録の市区町村",
            systemImageName: "map"
        )
        AppShortcut(
            intent: RecordedMunicipalitiesIntent(),
            phrases: [
                "\(.applicationName)で\(\.$period)記録した街を教えて",
                "\(.applicationName)で\(\.$period)どこに行った",
                "\(.applicationName)で最近の記録を教えて"
            ],
            shortTitle: "期間別の記録",
            systemImageName: "calendar"
        )
        // App Shortcutsは1つのアプリで10個まで。これで上限に達している。
        AppShortcut(
            intent: OpenMapIntent(),
            phrases: ["\(.applicationName)で地図を開いて", "\(.applicationName)の地図を開いて", "\(.applicationName)の地図を見せて"],
            shortTitle: "地図を開く",
            systemImageName: "map.circle"
        )
    }
}
