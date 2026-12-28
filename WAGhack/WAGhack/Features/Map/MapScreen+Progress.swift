import MapKit
import SwiftData
import SwiftUI

extension MapScreen {
    /// バッジ獲得の知らせを出してよいか。記録の流れ(保存中・地図の演出・儀式や誘いのシート)と旅の記録・設定を
    /// 見ている間は待ち、地図だけが見えている落ち着いた時に出す。シートの下に重ねても見えないためでもある。
    var canPresentBadgeAnnouncement: Bool {
        isActive && hasRecordedJapan && badgeAnnouncement == nil && sharingBadge == nil
            && shareMilestone == nil && shareMilestoneScope == nil
            && !sheets.isSheetExpanded && !sheets.isSettingsPresented
            && !ceremony.isPresentingVisit
            && areaEffect.phase != .placing && !viewModel.isBusy
    }

    /// 節目の知らせを出してよいか。バッジの知らせと同じ落ち着いた時で、バッジの知らせが待っていればそちらを先に出す。
    var canPresentShareMilestone: Bool {
        canPresentBadgeAnnouncement && badgeStore.pendingAnnouncement == nil
    }

    func refreshSummary(_ input: ExplorationInput) {
        summary = input.summarize()
        mapColors = MapProgressColors(summary)
        shareMilestoneStore.update(summary: summary)
    }

    /// バッジを評価し直す。訪問記録の集計が変わったときと、シェアし終えた回数・長押しの操作の段が変わったときに呼ぶ。
    func refreshBadges() {
        guard let progressSnapshot else { return }
        badgeStore.update(
            summary: summary,
            visitPoints: progressSnapshot.points,
            completedShareCount: completedShareCount,
            hiddenGestureLevel: HiddenGestureProgress.effectiveLevel(
                storedLevel: hiddenGestureLevel, legacyDetailOpenCount: legacyLongPressDetailOpenCount
            )
        )
    }

    /// 出せる状態になったら、少し落ち着くのを待ってからバッジ獲得の知らせを出す。
    /// 待つのは、儀式シートを閉じた直後や、保存から地図の演出・儀式シートへ移る隙間に割り込まないため。
    /// 待っている間に状態が変われば(`BadgeAnnouncementTrigger`が変わる)このタスクごと取り消される。
    func presentBadgeAnnouncementWhenCalm() async {
        guard canPresentBadgeAnnouncement, let pending = badgeStore.pendingAnnouncement else { return }
        do {
            try await Task.sleep(for: .milliseconds(800))
        } catch {
            // 取り消し(状態の変化)だけが投げられる。変化後の状態で走り直すタスクに任せる。
            return
        }
        // 見せ始めた時点で済んだことにし、アプリを閉じても同じ知らせを繰り返さない。
        badgeStore.markAnnounced(pending)
        withAnimation(reduceMotion ? nil : .easeOut(duration: 0.25)) {
            badgeAnnouncement = pending
        }
    }

    /// 知らせの閉じるボタンと、表示時間が過ぎたときに呼ばれる。地図に戻る区切りなので、評価の依頼の機会にする。
    func dismissBadgeAnnouncement() {
        withAnimation(reduceMotion ? nil : .easeOut(duration: 0.2)) {
            badgeAnnouncement = nil
        }
        reviewRequestGate.momentDidFinish(.badge, visitedMunicipalityCount: recordedMunicipalityCount)
    }

    /// 評価の依頼の条件に使う、記録した市区町村の数。
    var recordedMunicipalityCount: Int {
        savedPlaces.lazy.filter { $0.municipality != nil }.count
    }

    /// 知らせの「シェアする」。知らせを閉じてから、そのバッジのシェア画面を開く。
    func shareBadgeFromAnnouncement(_ id: BadgeID) {
        badgeAnnouncement = nil
        sharingBadge = BadgeShareRequest(id: id)
    }

    /// 知らせの「詳しく見る」。1種類ならその詳細を、まとめての知らせならバッジ図鑑を、旅の記録のシートで開く。
    /// どちらも旅の記録 → バッジ図鑑の階層に積み、戻る操作でそのまま図鑑・旅の記録まで遡れるようにする。
    func showBadgesFromAnnouncement() {
        guard let announcement = badgeAnnouncement else { return }
        badgeAnnouncement = nil
        var routes: [MapSheetRoute] = [.badgeCollection]
        if case .newlyEarned(let unlocks) = announcement, unlocks.count == 1, let unlock = unlocks.first {
            routes.append(.badge(unlock.id))
        }
        sheets.sheetPath = routes
        presentSheet(at: .large)
    }

    /// バッジの詳細の「地図で探す」。旅の記録のシートを閉じ、対象の地域へ地図を寄せる。
    /// 独自の地図機能は作らず、ふだんの地図(訪問済みの塗り分け)の上で未訪問の区域を探してもらう。
    func showBadgeArea(_ focus: BadgeMapFocus) {
        // 折りたたむと`handleExpansionChange`がpathとピンの選択を片付ける。
        sheets.isSheetExpanded = false
        camera.focusTask?.cancel()
        switch focus {
        case .area(let area):
            let center = CLLocationCoordinate2D(latitude: area.latitude, longitude: area.longitude)
            moveCamera(to: .region(MKCoordinateRegion(
                center: center, latitudinalMeters: area.spanMeters, longitudinalMeters: area.spanMeters
            )))
        case .municipality(let code, let prefectureCode):
            // 未訪問の街は地図の外にあることが多いので、その街の形を読み込んでから全体が収まるように寄せる。
            camera.focusTask = Task {
                await puzzleStore.prepareFocusRect(forMunicipality: code, prefectureCode: prefectureCode)
                guard !Task.isCancelled, let rect = puzzleStore.focusRect(forMunicipality: code) else { return }
                moveCamera(to: .rect(rect))
            }
        case .prefecture(let code):
            // 県の形のうち、どの島(本土・離島)を見せるかを決めるため、その県で記録した場所を基準にする。
            guard let coordinate = savedPlaces.first(where: { $0.municipality?.prefectureCode == code })?.coordinate else {
                return
            }
            camera.focusTask = Task {
                await puzzleStore.prepareFocusRect(forPrefecture: code)
                guard !Task.isCancelled else { return }
                if let rect = puzzleStore.focusRect(forPrefecture: code, containing: coordinate) {
                    moveCamera(to: .rect(rect))
                } else {
                    let span = Self.prefectureFallbackSpanMeters
                    moveCamera(to: .region(MKCoordinateRegion(center: coordinate, latitudinalMeters: span, longitudinalMeters: span)))
                }
            }
        }
    }
}
