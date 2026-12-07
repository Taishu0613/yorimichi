//
//  Municipality.swift
//  WAGhack
//

import Foundation
import SwiftData

@Model
final class Municipality {
    var code: String
    var prefectureName: String
    var municipalityName: String
    var prefectureKana: String
    var municipalityKana: String
    var isPrefecture: Bool
    var prefectureCode: String
    var historyTrivia: String
    var famousThingsTrivia: String
    /// みどころ(「この街でできること」)の一覧のJSON。順番が順位。中身は`YorimichiSpot.spots(fromJSON:)`で読む。
    /// 既定値はマイグレーションのため。既存の端末では、この列が空の行に次のマスタ同期で値が入る。
    var spotsJSON: String = ""

    init(
        code: String,
        prefectureName: String,
        municipalityName: String,
        prefectureKana: String,
        municipalityKana: String,
        isPrefecture: Bool,
        prefectureCode: String,
        historyTrivia: String,
        famousThingsTrivia: String,
        spotsJSON: String = ""
    ) {
        self.code = code
        self.prefectureName = prefectureName
        self.municipalityName = municipalityName
        self.prefectureKana = prefectureKana
        self.municipalityKana = municipalityKana
        self.isPrefecture = isPrefecture
        self.prefectureCode = prefectureCode
        self.historyTrivia = historyTrivia
        self.famousThingsTrivia = famousThingsTrivia
        self.spotsJSON = spotsJSON
    }

    @discardableResult
    func updateIfNeeded(from record: MunicipalityMasterRecord) -> Bool {
        guard prefectureName != record.prefectureName
                || municipalityName != record.municipalityName
                || prefectureKana != record.prefectureKana
                || municipalityKana != record.municipalityKana
                || isPrefecture != record.isPrefecture
                || prefectureCode != record.prefectureCode
                || historyTrivia != record.historyTrivia
                || famousThingsTrivia != record.famousThingsTrivia
                || spotsJSON != record.spotsJSON else {
            return false
        }

        prefectureName = record.prefectureName
        municipalityName = record.municipalityName
        prefectureKana = record.prefectureKana
        municipalityKana = record.municipalityKana
        isPrefecture = record.isPrefecture
        prefectureCode = record.prefectureCode
        historyTrivia = record.historyTrivia
        famousThingsTrivia = record.famousThingsTrivia
        spotsJSON = record.spotsJSON
        return true
    }
}

extension Municipality {
    /// 踏破率の集計と住所の照合に使う列だけを読み込む取り出し方(コード順)。
    ///
    /// みどころ・歴史・スポットの文章はマスタ全体で数MBあり、全件(約1,900件)をまるごと読むと、画面を開いた瞬間に
    /// メインスレッドが固まる(旅の記録のシートでは集計と合わせて約0.1秒、シミュレータで計測)。除外した列も、市区町村詳細などで実際に
    /// アクセスした時点でSwiftDataがその行だけ読み込む。
    /// - Parameter extraProperties: 一覧の行に出すなど、全件で使う列を足すとき(都道府県ページのみどころの1文など)。
    static func summaryDescriptor(
        adding extraProperties: [PartialKeyPath<Municipality>] = []
    ) -> FetchDescriptor<Municipality> {
        var descriptor = FetchDescriptor<Municipality>(sortBy: [SortDescriptor(\.code)])
        descriptor.propertiesToFetch = [
            \.code, \.prefectureCode, \.prefectureName, \.municipalityName, \.isPrefecture,
        ] + extraProperties
        return descriptor
    }

    /// `summaryDescriptor`を1つの都道府県の行(県そのものの行を含む)だけに絞ったもの。
    ///
    /// 踏破率の集計は都道府県ごとに独立している(`ExplorationProgressCalculator.summarize`)ので、県を絞って集計しても、
    /// その県の制覇率・政令指定都市・東京23区は全件で集計したときと同じになる。1つの県だけを見せる画面(都道府県のページ・
    /// 東京23区のページ)で使う。地図から区域の詳細を開くと、これらの画面も詳細の裏に積まれて同時に作られるため、
    /// 全件(約1,900件)をみどころの1文ごと読むと、シートが出る前にメインスレッドが固まっていた(シミュレータで計測)。
    static func summaryDescriptor(
        prefectureCode: String,
        adding extraProperties: [PartialKeyPath<Municipality>] = []
    ) -> FetchDescriptor<Municipality> {
        var descriptor = summaryDescriptor(adding: extraProperties)
        descriptor.predicate = #Predicate<Municipality> { $0.prefectureCode == prefectureCode }
        return descriptor
    }
}
