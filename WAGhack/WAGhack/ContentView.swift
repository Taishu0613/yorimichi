//
//  ContentView.swift
//  WAGhack
//
//  Created by 若杉泰周 on 2026/08/23.
//

import SwiftUI
import SwiftData

struct ContentView: View {
    private let modelContainer: ModelContainer?

    @State private var masterLoadState: MasterLoadState
    @State private var tutorialGate = TutorialGate()
    @State private var alertAnnouncementGate: NewMunicipalityAlertAnnouncementGate
    @State private var reviewRequestGate = ReviewRequestGate()
    /// アプリのルートで渡される。プレビューなど渡されない場所では通知のお知らせを出さない。
    @Environment(NewMunicipalityAlertMonitor.self) private var newMunicipalityAlert: NewMunicipalityAlertMonitor?
    @Environment(SoundController.self) private var soundController: SoundController?

    init(modelContainer: ModelContainer? = nil) {
        self.modelContainer = modelContainer
        _masterLoadState = State(initialValue: modelContainer == nil ? .ready : .idle)
        _alertAnnouncementGate = State(initialValue: NewMunicipalityAlertAnnouncementGate(
            hasRecordedPlaces: Self.hasRecordedPlaces(modelContainer: modelContainer)
        ))
    }

    /// 地図が操作の主役になってよい状態か。読み込み画面・チュートリアル・通知のお知らせの裏にいる間はfalse。
    private var isMapActive: Bool {
        masterLoadState.isReady && !tutorialGate.isPresented && !isAlertAnnouncementPresented
    }

    /// 通知の案内は、チュートリアルの後(既に記録がある人)か最初の記録の後(新規の人)に出す。いつ出すかはゲートが決める。
    private var isAlertAnnouncementPresented: Bool {
        masterLoadState.isReady && !tutorialGate.isPresented
            && alertAnnouncementGate.isPresented && newMunicipalityAlert != nil
    }

    var body: some View {
        ZStack {
            // 地図が常に主役で、記録一覧はMapScreenの常駐シートから辿る構成のためタブは持たない。
            // MapKitの初期化とマスタの読み込みは重く、チュートリアルの「はじめる」を押した瞬間に
            // まとめて走ると画面が固まって見えるため、読み込み画面・チュートリアルの裏で先に生成しておく。
            // 裏にいる間はisActive=falseにして、現在地取得(位置情報の許可ダイアログ)やシートの
            // 自動提示を止める(fullScreenCoverで重ねるとそれらの自動提示と競合するため、ZStackで重ねる)。
            MapScreen(
                isActive: isMapActive,
                isMasterReady: masterLoadState.isReady,
                onFirstVisitCelebrationFinished: { visitedMunicipalityCount in
                    alertAnnouncementGate.firstVisitCelebrationDidFinish()
                    // 通知の案内を出すときは重ねない(新規の人の最初の記録の後なので、件数の条件もまだ満たさない)。
                    if !alertAnnouncementGate.isPresented {
                        reviewRequestGate.firstVisitCelebrationDidFinish(visitedMunicipalityCount: visitedMunicipalityCount)
                    }
                }
            )
                .reviewRequest(reviewRequestGate)
                .allowsHitTesting(isMapActive)
                .accessibilityHidden(!isMapActive)

            if !masterLoadState.isReady {
                // 初期データ構築が終わるまではチュートリアルを出さない。構築中はメイン
                // スレッドが一時的にブロックされうるため、詩のフェード演出と同時に走らせると
                // アニメーションが固まって見えてしまう。ロード完了後にチュートリアルへ進む。
                masterLoadOverlay
                    .transition(.opacity)
                    // フェードアウト中も、入れ替わりで出てくるチュートリアル(zIndex 1)より手前に描く。
                    // 背景色が同じなので、読み込み画面が溶けて詩が浮かび上がるように見える。
                    .zIndex(2)
            } else if tutorialGate.isPresented {
                TutorialScreen(onFinish: { withAnimation { tutorialGate.markSeen() } })
                    // 閉じる時のフェードアウト中も地図より手前に描かれるよう、明示的に前面へ置く。
                    .zIndex(1)
                    .onAppear { soundController?.setBackgroundMusic(.main) }
                    .onDisappear { soundController?.setBackgroundMusic(.calm) }
            } else if isAlertAnnouncementPresented, let newMunicipalityAlert {
                NewMunicipalityAlertAnnouncement(timing: alertAnnouncementGate.timing) { mode in
                    withAnimation { alertAnnouncementGate.markSeen() }
                    if mode != .off {
                        newMunicipalityAlert.setMode(mode)
                    }
                }
                .transition(.opacity)
                .zIndex(1)
            }
        }
        .background(TapSoundObserver { soundController?.play(.tap) })
        .task {
            guard case .idle = masterLoadState else { return }
            await loadMunicipalityMaster()
        }
    }

    @ViewBuilder
    private var masterLoadOverlay: some View {
        switch masterLoadState {
        case .ready:
            EmptyView()
        case .idle:
            // 同期不要の起動では進捗表示を出さず、判定中の地図操作も許可しない。
            if tutorialGate.isPresented { Pop.night.ignoresSafeArea() }
        case .loading:
            MasterLoadBackdrop {
                VStack(spacing: 28) {
                    // 明朝体(serif)は使わず、システム標準のゴシック体(日本語はヒラギノ角ゴ)にする。
                    // Noto Sans JPに近い見た目を、フォントを同梱せずに得られる。
                    Text("よりみち")
                        .font(.largeTitle.weight(.bold))
                    VStack(spacing: 8) {
                        Text("旅の支度をしています")
                            .font(.title3)
                        // 詩の1連目(「47の都道府県と、1,700を超える市区町村」)と数字をそろえる。
                        Text("47の都道府県と、1,700を超える街を用意しています")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                    ProgressView()
                }
                .multilineTextAlignment(.center)
                .accessibilityElement(children: .combine)
            }
        case .failed(let message):
            MasterLoadBackdrop {
                ContentUnavailableView {
                    Label("旅の準備ができませんでした", systemImage: "exclamationmark.triangle")
                } description: {
                    Text(message)
                } actions: {
                    Button("再試行") {
                        Task {
                            await loadMunicipalityMaster()
                        }
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(.teal)
                }
            }
        }
    }

    /// 通知の案内をいつ出すか(`NewMunicipalityAlertAnnouncementGate.Timing`)を決めるため、記録が既にあるかを調べる。
    /// 件数を数えるだけなので初回描画前に同期で行っても軽い。失敗したら新規扱いにして、最初の記録の後に案内する。
    private static func hasRecordedPlaces(modelContainer: ModelContainer?) -> Bool {
        guard let modelContainer else { return false }
        let count = (try? modelContainer.mainContext.fetchCount(FetchDescriptor<SavedPlace>())) ?? 0
        return count > 0
    }

    private func loadMunicipalityMaster() async {
        guard let modelContainer else {
            masterLoadState = .ready
            return
        }

        do {
            let source = try await MunicipalityMasterSource.read()
            try Task.checkCancellation()
            let gate = MunicipalityMasterSyncGate()
            let count = try modelContainer.mainContext.fetchCount(FetchDescriptor<Municipality>())
            guard gate.needsSynchronization(fingerprint: source.fingerprint, storedMunicipalityCount: count) else {
                masterLoadState = .ready
                return
            }
            masterLoadState = .loading
            try await MunicipalityMasterStore.importMaster(source, into: modelContainer)
            gate.markSynchronized(fingerprint: source.fingerprint)
            withAnimation(.easeOut(duration: 0.4)) {
                masterLoadState = .ready
            }
        } catch is CancellationError {
            masterLoadState = .idle
        } catch {
            masterLoadState = .failed(error.localizedDescription)
        }
    }
}

/// 読み込み画面の背景。完了後に続くチュートリアルの詩のページ(TutorialStoryPage)と同じ夜色にそろえ、
/// 読み込み画面から詩へ切り替わる時に、別の画面へ飛んだように見せない。
private struct MasterLoadBackdrop<Content: View>: View {
    @ViewBuilder let content: Content

    var body: some View {
        ZStack {
            Pop.night
                .ignoresSafeArea()

            content
                .padding(24)
        }
        // 背景が常に暗いので、端末がライトモードでも文字・スピナーを暗い背景向けの色で描く。
        .environment(\.colorScheme, .dark)
    }
}

private enum MasterLoadState {
    case idle
    case loading
    case ready
    case failed(String)

    var isReady: Bool {
        if case .ready = self { true } else { false }
    }
}

#Preview {
    ContentView()
        .modelContainer(for: [SavedPlace.self, Municipality.self, VisitedPrefecture.self], inMemory: true)
}
