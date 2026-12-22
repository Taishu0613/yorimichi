import Testing
import UIKit
@testable import WAGhack

@MainActor
struct VisitExperienceTests {
    @Test func 見送った街は測位中も記憶し別の街に着いたら解除する() {
        let state = MapVisitPresentation()
        state.isPrefectureIntroPresented = true
        state.deferVisit(code: "13101")
        #expect(!state.isPresentingVisit)
        state.updateDestination(nil)
        state.updateDestination("13101")
        #expect(state.deferredCode == "13101")
        state.updateDestination("13102")
        #expect(state.deferredCode == nil)
        state.isMunicipalityInvitationPresented = true
        state.deferVisit(code: "13102")
        #expect(!state.isPresentingVisit)
        state.resumeVisit()
        #expect(state.deferredCode == nil)
    }

    @Test func 削除確認は選択した記録を保持し取り消せる() {
        let store = SavedPlacesStore()
        let place = SavedPlace(address: "記録", latitude: 0, longitude: 0)
        store.requestDeletion([place])
        #expect(store.pendingDeletion.first === place)
        store.cancelDeletion()
        #expect(store.pendingDeletion.isEmpty)
    }

    @Test func 旅の記録の県別の輪郭が全県揃う() {
        for code in 1...47 {
            #expect(UIImage(named: String(format: "TravelShape%02d", code)) != nil)
        }
    }

    @Test func 横浜市西区のスタンプに細かな境界を残す() async throws {
        let store = SilhouetteMapStore()
        await store.loadStampsIfNeeded(prefecture: "14")
        let west = try #require(store.stampMaps["14103"])
        let outline = try #require(west.areas.first?.rings.first)
        #expect(outline.count > 20)
    }

    @Test func スタンプは同じ県の市区町村をまとめて用意する() async {
        let store = SilhouetteMapStore()
        await store.loadStampsIfNeeded(prefecture: "13")
        #expect(store.stampMaps["13101"] != nil)
        #expect(store.stampMaps["13102"] != nil)
        #expect(store.stampMaps["01101"] == nil)
    }
}
