import AppIntents
import SwiftData
import Foundation

enum VoiceTopic {
    case town, highlight, legend

    @MainActor
    func answer(code: String, in container: ModelContainer) throws -> String {
        var request = FetchDescriptor<Municipality>(predicate: #Predicate { $0.code == code && !$0.isPrefecture })
        request.fetchLimit = 1
        let context = ModelContext(container)
        guard let town = try context.fetch(request).first else { throw VisitQuery.Failure.notReady }
        let name = town.prefectureName + town.municipalityName
        let text: String
        switch self {
        case .town: return name
        case .highlight: text = town.famousThingsTrivia
        case .legend: text = town.historyTrivia
        }
        let body = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let missing = self == .legend ? "特に有名な話はありません。" : "みどころの情報はありません。"
        return "\(name)です。\(body.isEmpty ? missing : body)"
    }
}

private extension AppIntent {
    @MainActor
    func answer(_ topic: VoiceTopic, store: TravelModeStore, container: ModelContainer) async throws -> String {
        if !store.canLocateDuringTrip && systemContext.currentMode != .foreground {
            try await continueInForeground("今いる街を確認するため、よりみちを開きます。", alwaysConfirm: false)
        }
        let code = try await VoiceLocation.code()
        return try topic.answer(code: code, in: container)
    }
}

struct PrefectureProgressIntent: AppIntent {
    static let title: LocalizedStringResource = "県内踏破率"
    static let authenticationPolicy: IntentAuthenticationPolicy = .requiresAuthentication
    @Dependency private var container: ModelContainer
    @Parameter(title: "都道府県", requestValueDialog: "どの都道府県ですか？")
    var prefecture: VisitPrefecture

    @MainActor
    func perform() async throws -> some IntentResult & ReturnsValue<Double> & ProvidesDialog {
        let area = try VisitQuery.progress(in: prefecture.rawValue, from: container)
        let count = area.progress
        let dialog: IntentDialog = "\(area.name)の踏破率は\(count.percentageText)です。\(count.total)市区町村のうち、\(count.visited)か所を記録済みです。"
        return .result(value: (count.fraction * 1000).rounded() / 10, dialog: dialog)
    }
}

struct StartTripIntent: AppIntent {
    static let title: LocalizedStringResource = "旅行モードを開始"
    static let authenticationPolicy: IntentAuthenticationPolicy = .requiresAuthentication
    static let supportedModes: IntentModes = .foreground(.immediate)
    @Dependency private var store: TravelModeStore

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        store.refresh()
        if store.isEnding { return .result(dialog: "旅行モードを終了中です。少し待ってから開始してください。") }
        if store.activityID != nil { return .result(dialog: "すでに旅行中です。") }
        store.start()
        guard store.activityID != nil else {
            let message = store.message ?? "旅行モードを開始できませんでした。"
            return .result(dialog: "\(message)")
        }
        return .result(dialog: "旅行モードを開始しました。")
    }
}

struct StopTripIntent: AppIntent {
    static let title: LocalizedStringResource = "旅行モードを終了"
    static let authenticationPolicy: IntentAuthenticationPolicy = .requiresAuthentication
    @Dependency private var store: TravelModeStore

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        if store.isEnding { return .result(dialog: "旅行モードを終了中です。") }
        let ended = await store.endFromShortcut()
        let dialog: IntentDialog = ended ? "旅行モードを終了しました。" : "旅行モードは停止中です。"
        return .result(dialog: dialog)
    }
}

struct CurrentTownIntent: AppIntent {
    static let title: LocalizedStringResource = "今いる街"
    static let authenticationPolicy: IntentAuthenticationPolicy = .requiresAuthentication
    static let supportedModes: IntentModes = [.background, .foreground(.dynamic)]
    @Dependency private var store: TravelModeStore
    @Dependency private var container: ModelContainer

    @MainActor
    func perform() async throws -> some IntentResult & ReturnsValue<String> & ProvidesDialog {
        let response = try await answer(.town, store: store, container: container)
        return .result(value: response, dialog: "\(response)です。")
    }
}

struct TownHighlightIntent: AppIntent {
    static let title: LocalizedStringResource = "この街のみどころ"
    static let authenticationPolicy: IntentAuthenticationPolicy = .requiresAuthentication
    static let supportedModes: IntentModes = [.background, .foreground(.dynamic)]
    @Dependency private var store: TravelModeStore
    @Dependency private var container: ModelContainer

    @MainActor
    func perform() async throws -> some IntentResult & ReturnsValue<String> & ProvidesDialog {
        let response = try await answer(.highlight, store: store, container: container)
        return .result(value: response, dialog: "\(response)")
    }
}

struct TownLegendIntent: AppIntent {
    static let title: LocalizedStringResource = "この街の都市伝説"
    static let authenticationPolicy: IntentAuthenticationPolicy = .requiresAuthentication
    static let supportedModes: IntentModes = [.background, .foreground(.dynamic)]
    @Dependency private var store: TravelModeStore
    @Dependency private var container: ModelContainer

    @MainActor
    func perform() async throws -> some IntentResult & ReturnsValue<String> & ProvidesDialog {
        let response = try await answer(.legend, store: store, container: container)
        return .result(value: response, dialog: "\(response)")
    }
}
