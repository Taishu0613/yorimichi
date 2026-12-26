import Foundation
import Testing
@testable import WAGhack

struct TravelDetailLinkTests {
    @Test(arguments: ["14103", "01101"])
    func 記録済みの市区町村コードを先頭のゼロも含めて復元する(code: String) throws {
        let url = try #require(TravelDetailLink.url(for: guide(code)))
        #expect(url.absoluteString == "yorimichi-travel://municipality/" + code)
        #expect(TravelDetailLink.destination(from: url) == .init(code: code))
    }

    @Test func ガイド未取得ではリンクを作らず未記録では作る() {
        #expect(TravelDetailLink.url(for: nil) == nil)
        #expect(TravelDetailLink.url(for: guide("14103", recorded: false)) != nil)
    }

    @Test func 都市伝説を表示中なら都市伝説へのリンクにする() throws {
        var town = guide("14103", legend: "伝説")
        town.showsLegend = true
        let url = try #require(TravelDetailLink.url(for: town))
        #expect(TravelDetailLink.destination(from: url) == .init(code: "14103", showsLegend: true))
        town = guide("14103")
        town.showsLegend = true
        let plain = try #require(TravelDetailLink.url(for: town))
        #expect(TravelDetailLink.destination(from: plain)?.showsLegend == false)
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
        "yorimichi-travel://municipality/141030",
        "yorimichi-travel://legend/14103/",
        "yorimichi-travel://legend/1410",
        "yorimichi-travel://trip"
    ])
    func 指定形式以外のリンクを拒否する(raw: String) throws {
        let url = try #require(URL(string: raw))
        #expect(TravelDetailLink.destination(from: url) == nil)
    }

    @Test func 旅行モードのリンクは決まった形だけを受け付ける() throws {
        #expect(TravelDetailLink.opensTrip(try #require(URL(string: "yorimichi-travel://trip"))))
        for raw in ["yorimichi-travel://trip/", "yorimichi-travel://trip?start=1", "yorimichi-travel://trips", "https://trip"] {
            #expect(!TravelDetailLink.opensTrip(try #require(URL(string: raw))))
        }
    }

    private func guide(_ code: String, recorded: Bool = true, legend: String? = nil) -> TravelAttributes.Guide {
        TravelAttributes.Guide(
            code: code, isRecorded: recorded, percentage: "", highlight: "", legend: legend
        )
    }
}

@MainActor
struct TravelDetailDestinationTests {
    private func arrival(recorded: Bool = false, current: String?, deferred: String? = nil, locating: Bool = true) -> MapSheetState.TravelArrival {
        MapSheetState.arrival(code: "14103", isRecorded: recorded, currentCode: current, deferredCode: deferred, isLocating: locating)
    }

    @Test func 記録済みの街は現在地を待たずに開く() {
        #expect(arrival(recorded: true, current: nil) == .open)
        #expect(arrival(recorded: true, current: "14103") == .open)
    }

    @Test func 未記録の街にいる間は記録の誘いに任せる() {
        #expect(arrival(current: nil) == .wait)
        #expect(arrival(current: "14103") == .invite)
    }

    @Test func 未記録でも見送った後や街を離れた後は開く() {
        #expect(arrival(current: "14103", deferred: "14103") == .open)
        #expect(arrival(current: "13101") == .open)
        #expect(arrival(current: nil, locating: false) == .open)
    }
}
