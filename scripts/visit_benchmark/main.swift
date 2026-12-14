import CoreLocation
import Foundation
import SwiftData

// MapViewModel の UI 依存を持ち込まないため、保存に渡す入力型だけを再現する。
struct MunicipalityVisit {
    let localizedAddress: String
    let location: CLLocation
    let municipality: Municipality
}

let data = try Data(contentsOf: URL(fileURLWithPath: "LocalGovernmentCodeJapan_Knowledge.csv"))
let rows = try MunicipalityMasterImporter().records(from: data)
let folder = URL(fileURLWithPath: CommandLine.arguments[0]).deletingLastPathComponent()

for size in [10, 1000] {
    let store = folder.appendingPathComponent(UUID().uuidString + ".store")
    let configuration = ModelConfiguration(url: store, cloudKitDatabase: .none)
    let container = try ModelContainer(for: Municipality.self, SavedPlace.self, configurations: configuration)
    let context = container.mainContext
    context.autosaveEnabled = false
    let models = rows.map { row in
        let model = Municipality(
            code: row.code, prefectureName: row.prefectureName, municipalityName: row.municipalityName,
            prefectureKana: row.prefectureKana, municipalityKana: row.municipalityKana,
            isPrefecture: row.isPrefecture, prefectureCode: row.prefectureCode,
            historyTrivia: row.historyTrivia, famousThingsTrivia: row.famousThingsTrivia, spotsJSON: row.spotsJSON
        )
        context.insert(model)
        return model
    }
    let towns = models.filter { $0.code == "13101" } + models.filter { !$0.isPrefecture && $0.code != "13101" }
    precondition(towns.first?.code == "13101" && towns.count >= size)
    for index in 0..<size {
        context.insert(SavedPlace(address: "test", latitude: 35, longitude: 139,
                                  municipality: towns[index * towns.count / size]))
    }
    try context.save()
    let recorder = MapVisitRecorder()
    let codes = Set(try context.fetch(FetchDescriptor<SavedPlace>()).compactMap { $0.municipality?.code })
    let fresh = towns.filter { !codes.contains($0.code) && $0.prefectureCode == "13" }
    precondition(fresh.count >= 10)
    for kind in ["repeat", "first"] {
        for index in 0..<10 {
            let town = kind == "repeat" ? towns[0] : fresh[index]
            let visit = MunicipalityVisit(localizedAddress: "test\(index)",
                                          location: CLLocation(latitude: 35 + Double(index) / 100, longitude: 139),
                                          municipality: town)
            let start = DispatchTime.now().uptimeNanoseconds
            let result = try recorder.record(visit, municipalities: models, context: context)
            let milliseconds = Double(DispatchTime.now().uptimeNanoseconds - start) / 1e6
            precondition(result.isFirstVisit == (kind == "first"))
            print("VISIT", size, kind, index, milliseconds)
        }
    }
    let count = try context.fetchCount(FetchDescriptor<SavedPlace>())
    precondition(count == size + 10)
}
