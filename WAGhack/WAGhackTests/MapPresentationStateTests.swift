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

    @Test func 地図の横の欄に並べている間はシートを開かず経路だけ切り替える() async throws {
        let sheet = MapSheetState()
        sheet.setUsesSidePanel(true)
        sheet.sheetPath = [.prefecture(code: "13", name: "東京都")]
        sheet.present(at: .medium)
        #expect(!sheet.isSheetExpanded)
        #expect(sheet.sheetDetent == .medium)
        sheet.presentAfterDismissal()
        try await Task.sleep(for: .milliseconds(450))
        #expect(!sheet.isSheetExpanded)
        #expect(sheet.sheetPath == [.prefecture(code: "13", name: "東京都")])
    }

    @Test func 欄とシートを切り替えても見ていた階層を残す() {
        let sheet = MapSheetState()
        sheet.sheetPath = [.prefecture(code: "13", name: "東京都")]
        sheet.present(at: .large)
        // 開く(広がる): シートを閉じて同じ階層を欄に出す。
        sheet.setUsesSidePanel(true)
        #expect(!sheet.isSheetExpanded)
        #expect(sheet.sheetPath == [.prefecture(code: "13", name: "東京都")])
        // 閉じる(狭まる): 奥の階層を見ていたらシートで見せ続ける。
        sheet.setUsesSidePanel(false)
        #expect(sheet.isSheetExpanded)
        // 一覧だけなら地図だけに戻す。
        sheet.isSheetExpanded = false
        sheet.sheetPath = []
        sheet.setUsesSidePanel(true)
        sheet.setUsesSidePanel(false)
        #expect(!sheet.isSheetExpanded)
    }

    @Test func 横長で広い画面だけ旅の記録を横に並べる() {
        typealias Layout = MapSidePanelLayout
        // iPhone Duoを開いた内側の画面(横向き)・iPadの横向き
        #expect(Layout.geometry(forContainer: CGSize(width: 951, height: 669)) == .init(panelWidth: 361))
        #expect(Layout.geometry(forContainer: CGSize(width: 1366, height: 1024)) == .init(panelWidth: 400))
        // 縦長(iPadの縦向き)と、並べると地図が狭すぎる幅
        #expect(Layout.geometry(forContainer: CGSize(width: 834, height: 1194)) == nil)
        #expect(Layout.geometry(forContainer: CGSize(width: 700, height: 500)) == nil)
        // 結果は変数に入れてから確かめる。Xcode 27.3のSwift Testingでは、#expectの中に直接書いた呼び出しに
        // .compactを渡すと、アプリ本体と違ってtrueが返った(本体の判定はfalseで正しい)。
        let usesOnCompact = Layout.usesSidePanel(horizontalSizeClass: .compact, geometry: .init(panelWidth: 361))
        let usesOnRegular = Layout.usesSidePanel(horizontalSizeClass: .regular, geometry: .init(panelWidth: 361))
        #expect(!usesOnCompact)
        #expect(usesOnRegular)
    }

    @Test func 半分折ったときは折り目の左に欄を収める() {
        typealias Layout = MapSidePanelLayout
        let size = CGSize(width: 951, height: 669)
        #expect(Layout.geometry(forContainer: size, fold: 465.5...485.5) == .init(panelWidth: 465, foldWidth: 21))
        // iPhone Duoのシミュレータで測った値(右のセーフエリアを除いた867pt幅、折り目40pt)
        #expect(Layout.geometry(forContainer: CGSize(width: 867, height: 635), fold: 455.5...495.5) == .init(panelWidth: 455, foldWidth: 41))
        // 端に寄りすぎた折り目では、折り目の無いときと同じ幅にする
        #expect(Layout.geometry(forContainer: size, fold: 100...120) == .init(panelWidth: 361))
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
