//
//  MunicipalityMasterStore.swift
//  WAGhack
//

import SwiftData

@ModelActor
actor MunicipalityMasterStore {
    // モデルコンテキストもUIから離れた場所で生成し、SwiftDataモデルは外へ渡さない。
    @concurrent
    static func importMaster(_ source: MunicipalityMasterSource, into container: ModelContainer) async throws {
        let records = try MunicipalityMasterImporter().records(from: source.data)
        try Task.checkCancellation()
        let store = MunicipalityMasterStore(modelContainer: container)
        try await store.synchronize(records: records)
    }

    func synchronize(records: [MunicipalityMasterRecord]) throws {
        guard !records.isEmpty else { throw MunicipalityMasterImportError.incompleteMaster }
        var importedCodes = Set<String>()
        for record in records {
            guard importedCodes.insert(record.code).inserted else {
                throw MunicipalityMasterImportError.duplicateCode(record.code)
            }
        }
        let existingMunicipalities = try modelContext.fetch(FetchDescriptor<Municipality>())
        var municipalityByCode: [String: Municipality] = [:]
        var duplicateMunicipalities: [Municipality] = []

        for municipality in existingMunicipalities {
            if municipalityByCode[municipality.code] == nil {
                municipalityByCode[municipality.code] = municipality
            } else {
                duplicateMunicipalities.append(municipality)
            }
        }

        let obsolete = municipalityByCode.values.filter { !importedCodes.contains($0.code) }
        // 削除候補がある同期だけ履歴を照合する。重複の削除で訪問先がnilになる前に正本へ付け替える。
        if !duplicateMunicipalities.isEmpty || !obsolete.isEmpty {
            let visits = try modelContext.fetch(FetchDescriptor<SavedPlace>())
            var visitedCodes = Set<String>()
            for visit in visits {
                guard let area = visit.municipality, let canonical = municipalityByCode[area.code] else { continue }
                visitedCodes.insert(area.code)
                if area !== canonical { visit.municipality = canonical }
            }
            for duplicate in duplicateMunicipalities {
                modelContext.delete(duplicate)
            }
            for area in obsolete where !visitedCodes.contains(area.code) {
                modelContext.delete(area)
            }
        }

        for record in records {
            if let municipality = municipalityByCode[record.code] {
                municipality.updateIfNeeded(from: record)
            } else {
                let municipality = Municipality(record: record)
                modelContext.insert(municipality)
                municipalityByCode[record.code] = municipality
            }
        }

        guard modelContext.hasChanges else { return }

        do {
            try modelContext.save()
        } catch {
            modelContext.rollback()
            throw error
        }
    }
}

private extension Municipality {
    convenience init(record: MunicipalityMasterRecord) {
        self.init(
            code: record.code,
            prefectureName: record.prefectureName,
            municipalityName: record.municipalityName,
            prefectureKana: record.prefectureKana,
            municipalityKana: record.municipalityKana,
            isPrefecture: record.isPrefecture,
            prefectureCode: record.prefectureCode,
            historyTrivia: record.historyTrivia,
            famousThingsTrivia: record.famousThingsTrivia,
            spotsJSON: record.spotsJSON
        )
    }
}
