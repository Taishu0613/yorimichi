import Foundation
import Testing
@testable import WAGhack

struct TravelDetailLinkTests {
    @Test(arguments: ["14103", "01101"])
    func 記録済みの市区町村コードを先頭のゼロも含めて復元する(code: String) throws {
        let url = try #require(TravelDetailLink.url(for: guide(code)))
        #expect(url.absoluteString == "yorimichi-travel://municipality/" + code)
        #expect(TravelDetailLink.code(from: url) == code)
    }

    @Test func 未記録とガイド未取得ではリンクを作らない() {
        #expect(TravelDetailLink.url(for: nil) == nil)
        #expect(TravelDetailLink.url(for: guide("14103", recorded: false)) == nil)
    }

    @Test(arguments: ["", "1410", "141030", "14a03", "１４１０３", "1410/", "1410?"])
    func 半角数字五桁以外からリンクを作らない(code: String) {
        #expect(TravelDetailLink.url(for: guide(code)) == nil)
    }

    @Test(arguments: [
        "https://municipality/14103",
        "yorimichi-travel://other/14103",
        "yorimichi-travel://user@municipality/14103",
        "yorimichi-travel://municipality:80/14103",
        "yorimichi-travel://municipality/14103/",
        "yorimichi-travel://municipality/14103?x=1",
        "yorimichi-travel://municipality/14103#more",
        "yorimichi-travel://municipality/%314103",
        "yorimichi-travel://municipality/１４１０３",
        "yorimichi-travel://municipality/1410A",
        "yorimichi-travel://municipality/1410",
        "yorimichi-travel://municipality/141030"
    ])
    func 指定形式以外のリンクを拒否する(raw: String) throws {
        let url = try #require(URL(string: raw))
        #expect(TravelDetailLink.code(from: url) == nil)
    }

    private func guide(_ code: String, recorded: Bool = true) -> TravelAttributes.Guide {
        TravelAttributes.Guide(
            code: code, isRecorded: recorded, percentage: "", highlight: "", legend: nil
        )
    }
}

@MainActor
struct TravelDetailDestinationTests {
    @Test func タップした街を記録から再確認して削除済みなら開かない() {
        let sheets = MapSheetState()
        let town = Municipality(code: "14103", prefectureName: "神奈川県", municipalityName: "横浜市西区",
                                prefectureKana: "", municipalityKana: "", isPrefecture: false, prefectureCode: "14",
                                historyTrivia: "", famousThingsTrivia: "")
        let place = SavedPlace(address: "", latitude: 0, longitude: 0, municipality: town)
        sheets.pendingTravelCode = "13101"
        #expect(sheets.recordedDestination(in: [place]) == nil)
        sheets.pendingTravelCode = "14103"
        #expect(sheets.recordedDestination(in: [place]) === town)
        #expect(sheets.recordedDestination(in: []) == nil)
    }
}
