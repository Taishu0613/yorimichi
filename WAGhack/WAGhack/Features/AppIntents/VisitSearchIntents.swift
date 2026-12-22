import AppIntents
import Foundation
import SwiftData

struct UnvisitedMunicipalitiesIntent: AppIntent {
    static let title: LocalizedStringResource = "未記録の市区町村を調べる"
    static let description = IntentDescription("選んだ都道府県で、旅の記録にない市区町村の一覧を返します。")
    static let authenticationPolicy: IntentAuthenticationPolicy = .requiresAuthentication

    @Dependency private var modelContainer: ModelContainer
    @Parameter(title: "都道府県", requestValueDialog: "どの都道府県ですか？")
    var prefecture: VisitPrefecture

    @MainActor
    func perform() async throws -> some IntentResult & ReturnsValue<[String]> & ProvidesDialog {
        let names = try VisitQuery.unvisited(in: prefecture.rawValue, from: modelContainer)
        guard let title = VisitPrefecture.caseDisplayRepresentations[prefecture]?.title else {
            throw VisitQuery.Failure.unreadable
        }
        let area = String(localized: title)
        let dialog: IntentDialog = names.isEmpty
            ? "\(area)の市区町村はすべて記録済みです。"
            : "\(area)で未記録の市区町村は\(names.count)件です。\(VisitListPreview.text(names))です。"
        return .result(value: names, dialog: dialog)
    }
}

struct RecordedMunicipalitiesIntent: AppIntent {
    static let title: LocalizedStringResource = "期間別に記録した街を調べる"
    static let description = IntentDescription("最後に記録した日が指定期間に入る市区町村を新しい順に返します。同じ街を再記録すると以前の期間には表示されません。")
    static let authenticationPolicy: IntentAuthenticationPolicy = .requiresAuthentication

    @Dependency private var modelContainer: ModelContainer
    @Parameter(title: "期間", default: .thisMonth)
    var period: VisitPeriod

    @MainActor
    func perform() async throws -> some IntentResult & ReturnsValue<[String]> & ProvidesDialog {
        let interval = try period.interval(containing: .now, calendar: .current)
        let names = try VisitQuery.recorded(in: interval, from: modelContainer)
        let label = period.rawValue
        let dialog: IntentDialog = names.isEmpty
            ? "最終記録日が\(label)の市区町村はありません。"
            : "最終記録日が\(label)の市区町村は\(names.count)件です。\(VisitListPreview.text(names))です。"
        return .result(value: names, dialog: dialog)
    }
}

enum VisitListPreview {
    static func text(_ names: [String]) -> String {
        let preview = names.prefix(3).joined(separator: "、")
        return names.count > 3 ? preview + "など" : preview
    }
}

nonisolated enum VisitPeriod: String, AppEnum {
    case today = "今日"
    case yesterday = "昨日"
    case thisWeek = "今週"
    case lastWeek = "先週"
    case thisMonth = "今月"
    case lastMonth = "先月"
    case thisYear = "今年"
    case lastYear = "去年"

    static let typeDisplayRepresentation: TypeDisplayRepresentation = "記録の期間"
    static let caseDisplayRepresentations: [VisitPeriod: DisplayRepresentation] = [
        .today: "今日", .yesterday: "昨日", .thisWeek: "今週", .lastWeek: "先週",
        .thisMonth: "今月", .lastMonth: "先月", .thisYear: "今年", .lastYear: "去年"
    ]

    func interval(containing date: Date, calendar: Calendar) throws -> DateInterval {
        let unit: Calendar.Component
        switch self {
        case .today, .yesterday: unit = .day
        case .thisWeek, .lastWeek: unit = .weekOfYear
        case .thisMonth, .lastMonth: unit = .month
        case .thisYear, .lastYear: unit = .year
        }
        guard let current = calendar.dateInterval(of: unit, for: date) else {
            throw PeriodError.invalidDate
        }
        switch self {
        case .today, .thisWeek, .thisMonth, .thisYear:
            return current
        case .yesterday, .lastWeek, .lastMonth, .lastYear:
            // 月末の日付や夏時間に左右されないよう、今の期間の開始直前から求める。
            guard let previous = calendar.dateInterval(of: unit, for: current.start.addingTimeInterval(-1)) else {
                throw PeriodError.invalidDate
            }
            return previous
        }
    }

    private enum PeriodError: LocalizedError {
        case invalidDate
        var errorDescription: String? { "指定された期間を確認できませんでした。" }
    }
}
