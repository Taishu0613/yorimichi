import Foundation
import Testing
@testable import WAGhack

@MainActor
struct MunicipalityFirstVisitModeTests {
    @Test func 記録前の誘いには詳細とシェアを出さない() {
        let town = municipality()
        let mode = MunicipalityFirstVisitMode.invitation(municipality: town, save: {})
        #expect(mode.municipality === town)
        #expect(mode.designatedCity == nil)
        #expect(!mode.isMilestone)
        #expect(!mode.showsDetailLink)
        #expect(mode.shareSubject == nil)
        #expect(mode.title == "初めての街です！")
        #expect(mode.subtitle.contains(town.municipalityName))
    }

    @Test func 初訪問のシェアには実際の記録日時と訪問先を渡す() throws {
        let town = municipality()
        let date = Date(timeIntervalSince1970: 1_700_000_000)
        let result = MapVisitResult(
            municipalityName: town.municipalityName, isFirstVisit: true, milestone: nil, recordedAt: date
        )
        let mode = MunicipalityFirstVisitMode.celebration(result: result, municipality: town)
        #expect(!mode.isMilestone)
        #expect(mode.showsDetailLink)
        #expect(mode.title == result.title)
        #expect(mode.subtitle.contains(town.municipalityName))
        let subject = try #require(mode.shareSubject)
        #expect(subject.firstVisitDate == date)
        #expect(subject.target.code == town.code)
        #expect(subject.target.prefectureName == town.prefectureName)
        #expect(subject.isVisited)
    }

    @Test func 再訪では詳細を開けるが初訪問カードを作らない() {
        let town = municipality()
        let result = MapVisitResult(municipalityName: town.municipalityName, isFirstVisit: false, milestone: nil)
        let mode = MunicipalityFirstVisitMode.celebration(result: result, municipality: town)
        #expect(mode.showsDetailLink)
        #expect(mode.shareSubject == nil)
    }

    @Test func 自治体が不明でも記録結果を伝え詳細とシェアは出さない() {
        let result = MapVisitResult(municipalityName: "横浜市", isFirstVisit: true, milestone: nil)
        let mode = MunicipalityFirstVisitMode.celebration(result: result, municipality: nil)
        #expect(mode.title == result.title)
        #expect(mode.subtitle.contains("横浜市"))
        #expect(!mode.showsDetailLink)
        #expect(mode.shareSubject == nil)
    }

    @Test func 区の初訪問で市と節目を同時に祝ってもシェア対象は区のまま() {
        let ward = municipality()
        let city = municipality(code: "14100", name: "横浜市")
        let result = MapVisitResult(
            municipalityName: ward.municipalityName, isFirstVisit: true, milestone: 25, firstDesignatedCityCode: city.code
        )
        let mode = MunicipalityFirstVisitMode.celebration(result: result, municipality: ward, designatedCity: city)
        #expect(mode.isMilestone)
        #expect(mode.title == result.title)
        #expect(mode.subtitle.contains("25%"))
        #expect(mode.designatedCity === city)
        #expect(mode.municipality === ward)
        #expect(mode.shareSubject?.target.code == ward.code)
    }

    private func municipality(code: String = "14101", name: String = "横浜市鶴見区") -> Municipality {
        Municipality(code: code, prefectureName: "神奈川県", municipalityName: name,
                     prefectureKana: "", municipalityKana: "", isPrefecture: false,
                     prefectureCode: "14", historyTrivia: "", famousThingsTrivia: "")
    }
}
