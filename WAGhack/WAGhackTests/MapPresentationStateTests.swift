import SwiftUI
import Testing
@testable import WAGhack

@MainActor
struct MapPresentationStateTests {
    @Test func 詳細の表示待ちをキャンセルしても後から開かない() async throws {
        let sheet = MapSheetState()
        sheet.sheetPath = [.prefecture(code: "13", name: "東京都")]
        sheet.presentAfterDismissal()
        sheet.reset()
        try await Task.sleep(for: .milliseconds(450))
        #expect(!sheet.isSheetExpanded)
        #expect(sheet.sheetPath.isEmpty)
    }

    @Test func ピンを選び直したら古い待機が中段を上書きしない() async throws {
        let sheet = MapSheetState()
        sheet.presentAfterDismissal()
        sheet.present(at: .medium)
        try await Task.sleep(for: .milliseconds(450))
        #expect(sheet.isSheetExpanded)
        #expect(sheet.sheetDetent == .medium)
    }

    @Test func 設定への切り替えや非表示で先積みした経路だけを破棄する() {
        let sheet = MapSheetState()
        sheet.sheetPath = [.prefecture(code: "13", name: "東京都")]
        sheet.presentAfterDismissal()
        sheet.isSettingsPresented = true
        #expect(sheet.sheetPath.isEmpty)
        sheet.isSettingsPresented = false
        sheet.sheetPath = [.prefecture(code: "14", name: "神奈川県")]
        sheet.presentAfterDismissal()
        sheet.sheetPath = [.badgeCollection]
        sheet.cancelPending()
        #expect(sheet.sheetPath == [.badgeCollection])
    }

    @Test func 記録前の誘いとお祝いの表示状態を区別する() {
        let state = MapVisitPresentation()
        #expect(!state.isPresentingVisit)
        state.isMunicipalityInvitationPresented = true
        #expect(state.isPresentingVisit && !state.isPresentingCeremony)
        state.isMunicipalityInvitationPresented = false
        state.isMunicipalityCelebrationPresented = true
        #expect(state.isPresentingVisit && state.isPresentingCeremony)
    }

    @Test func 市内で訪問した区が増えた時だけ全区制覇に変わる() {
        let entries = [("14100","横浜市"), ("14101","横浜市鶴見区"), ("14102","横浜市神奈川区")].map {
            ExplorationMunicipality(code: $0.0, name: $0.1, prefectureCode: "14", prefectureName: "神奈川県", isPrefecture: false)
        }
        func colors(_ codes: Set<String>) -> MapProgressColors {
            MapProgressColors(ExplorationProgressCalculator().summarize(municipalities: entries, visitedCodes: codes))
        }
        #expect(colors([]).visitedCityWards.isEmpty)
        let partial = colors(["14101"])
        #expect(partial.visitedCityWards == ["14101","14102"])
        #expect(partial.completed.isEmpty)
        let full = colors(["14101","14102"])
        #expect(full.completed == ["14"])
        #expect(full.levels["14"] == .complete)
    }
}
