//
//  MunicipalityMasterImporter.swift
//  WAGhack
//

import Foundation

nonisolated struct MunicipalityMasterRecord: Equatable, Sendable {
    let code: String
    let prefectureName: String
    let municipalityName: String
    let prefectureKana: String
    let municipalityKana: String
    let isPrefecture: Bool
    let prefectureCode: String
    let historyTrivia: String
    let famousThingsTrivia: String
    let spotsJSON: String
}

nonisolated struct MunicipalityMasterImporter {
    static let resourceName = "LocalGovernmentCodeJapan_Knowledge"
    // 同梱マスタの改定時に件数とテストも更新する。末尾が欠けたCSVで既存行を消さない。
    static let expectedRecordCount = 1_965
    private static let expectedHeader = [
        "行政区域コード", "都道府県名\n（漢字）", "市区町村名\n（漢字）",
        "都道府県名\n（ｶﾅ）", "市区町村名\n（ｶﾅ）", "都道府県真偽値",
        "都道府県コード", "豆知識(歴史)", "豆知識(有名なもの)", "みどころ(JSON)"
    ]

    private let parser = CSVParser()

    func records(from source: String) throws -> [MunicipalityMasterRecord] {
        let rows = try parser.parse(source)
        let header = rows.first?.map { $0.replacingOccurrences(of: "\r\n", with: "\n") }
        guard header == Self.expectedHeader else {
            throw MunicipalityMasterImportError.invalidHeader
        }

        var codes = Set<String>()
        var prefectures: [String: String] = [:]
        let records = try rows.dropFirst().enumerated().map { offset, row in
            guard row.count == Self.expectedHeader.count else {
                throw MunicipalityMasterImportError.invalidColumnCount(row: offset + 2)
            }

            let code = row[0]
            let isPrefecture = code.hasSuffix("000")
            guard code.utf8.count == 5, code.utf8.allSatisfy({ (48...57).contains($0) }),
                  row[6] == String(code.prefix(2)), ("01"..."47").contains(row[6]),
                  row[5] == (isPrefecture ? "TRUE" : "FALSE"),
                  isPrefecture == row[2].isEmpty else {
                throw MunicipalityMasterImportError.invalidArea(row: offset + 2)
            }
            guard codes.insert(code).inserted else {
                throw MunicipalityMasterImportError.duplicateCode(code)
            }
            if isPrefecture { prefectures[row[6]] = row[1] }
            guard !row[1].allSatisfy({ $0.isWhitespace }),
                  isPrefecture || !row[2].allSatisfy({ $0.isWhitespace }) else {
                throw MunicipalityMasterImportError.missingRequiredValue(row: offset + 2)
            }

            return MunicipalityMasterRecord(
                code: row[0],
                prefectureName: row[1],
                municipalityName: row[2],
                prefectureKana: row[3],
                municipalityKana: row[4],
                isPrefecture: isPrefecture,
                prefectureCode: row[6],
                historyTrivia: row[7],
                famousThingsTrivia: row[8],
                spotsJSON: row[9]
            )
        }
        guard records.count == Self.expectedRecordCount, prefectures.count == 47,
              records.allSatisfy({ prefectures[$0.prefectureCode] == $0.prefectureName }) else {
            throw MunicipalityMasterImportError.incompleteMaster
        }
        return records
    }

    func records(from data: Data) throws -> [MunicipalityMasterRecord] {
        guard let text = String(data: data, encoding: .utf8) else {
            throw MunicipalityMasterImportError.invalidEncoding
        }
        return try records(from: text)
    }

    /// アプリに同梱した市区町村マスタCSVの中身。同期の要否判定(MunicipalityMasterSyncGateの指紋)と
    /// 読み込みの両方が同じ中身を参照するよう、ファイルの場所の解決をここに集める。
    static func sourceData(bundle: Bundle = .main) throws -> Data {
        guard let url = bundle.url(forResource: resourceName, withExtension: "csv") else {
            throw MunicipalityMasterImportError.resourceNotFound
        }
        return try Data(contentsOf: url)
    }
}

nonisolated enum MunicipalityMasterImportError: LocalizedError, Equatable {
    case resourceNotFound
    case invalidEncoding
    case invalidArea(row: Int)
    case duplicateCode(String)
    case incompleteMaster
    case invalidHeader
    case invalidColumnCount(row: Int)
    case missingRequiredValue(row: Int)

    var errorDescription: String? {
        switch self {
        case .resourceNotFound:
            "市区町村マスタCSVがアプリ内に見つかりません。"
        case .invalidEncoding:
            "市区町村マスタCSVがUTF-8ではありません。"
        case .invalidArea(let row):
            "市区町村マスタCSVの\(row)行目の行政区域が正しくありません。"
        case .duplicateCode(let code):
            "市区町村マスタCSVの行政区域コード\(code)が重複しています。"
        case .incompleteMaster:
            "市区町村マスタCSVの件数または都道府県の対応が正しくありません。"
        case .invalidHeader:
            "市区町村マスタCSVのヘッダーが正しくありません。"
        case .invalidColumnCount(let row):
            "市区町村マスタCSVの\(row)行目の列数が正しくありません。"
        case .missingRequiredValue(let row):
            "市区町村マスタCSVの\(row)行目に必須項目がありません。"
        }
    }
}
