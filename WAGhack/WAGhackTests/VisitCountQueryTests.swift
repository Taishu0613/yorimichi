import SwiftData
import Testing
@testable import WAGhack

@MainActor
struct VisitCountQueryTests {
    @Test func マスタ準備前と訪問ゼロ件を区別する() throws {
        let container = try makeContainer()
        #expect(throws: VisitQuery.Failure.notReady) {
            try VisitQuery.read(from: container)
        }
        container.mainContext.insert(municipality("23101", "名古屋市千種区"))
        try container.mainContext.save()
        #expect(try VisitQuery.read(from: container) == 0)
    }

    @Test func 親市と未紐付けと重複を除き保存と削除を反映する() throws {
        let container = try makeContainer()
        let context = container.mainContext
        let city = municipality("23100", "名古屋市")
        let ward = municipality("23101", "名古屋市千種区")
        let other = municipality("23102", "名古屋市東区")
        context.insert(city)
        context.insert(ward)
        context.insert(other)
        context.insert(visit(city))
        context.insert(visit(nil))
        try context.save()
        #expect(try VisitQuery.read(from: container) == 0)

        let removable = visit(other)
        context.insert(visit(ward))
        context.insert(visit(ward))
        context.insert(removable)
        try context.save()
        #expect(try VisitQuery.read(from: container) == 2)
        context.delete(removable)
        try context.save()
        #expect(try VisitQuery.read(from: container) == 1)
    }

    private func makeContainer() throws -> ModelContainer {
        try ModelContainer(
            for: Municipality.self, SavedPlace.self,
            configurations: ModelConfiguration(isStoredInMemoryOnly: true)
        )
    }

    private func municipality(_ code: String, _ name: String) -> Municipality {
        Municipality(
            code: code, prefectureName: "愛知県", municipalityName: name,
            prefectureKana: "", municipalityKana: "", isPrefecture: false,
            prefectureCode: "23", historyTrivia: "", famousThingsTrivia: ""
        )
    }

    private func visit(_ municipality: Municipality?) -> SavedPlace {
        SavedPlace(address: "", latitude: 0, longitude: 0, municipality: municipality)
    }
}
