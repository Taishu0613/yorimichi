import MapKit
import SwiftData
import SwiftUI

extension MapScreen {
    /// この都道府県が(市区町村の記録・都道府県単独の記録のどちらの意味でも)まだ一度も記録されていないか。
    /// 記録済みの市区町村があればその都道府県も既に記録済みなので、再訪問(isCurrentPlaceVisited)のときは必ずfalseになる。
    private var isFirstPrefectureVisit: Bool {
        guard let code = viewModel.currentVisit?.municipality.prefectureCode else { return false }
        let hasMunicipalityRecord = savedPlaces.contains { $0.municipality?.prefectureCode == code }
        let hasExplicitRecord = visitedPrefectures.contains { $0.code == code }
        return !hasMunicipalityRecord && !hasExplicitRecord
    }

    // 旅行の測位と地図の現在地は別に更新される。違う街の記録操作を出さない。
    var matchesTravelTown: Bool {
        guard let place = mapTravel?.place else { return true }
        return place.matchesTown(viewModel.currentVisit?.municipality.code)
    }

    var deferredMunicipality: Municipality? {
        guard let municipality = viewModel.currentVisit?.municipality,
              ceremony.deferredCode == municipality.code, !isCurrentPlaceVisited else { return nil }
        return municipality
    }

    func deferCurrentVisit() {
        guard let municipality = viewModel.currentVisit?.municipality else { return }
        ceremony.deferVisit(code: municipality.code)
    }

    func resumeCurrentVisit() {
        guard matchesTravelTown, deferredMunicipality != nil, !viewModel.isBusy else { return }
        ceremony.resumeVisit()
        if isFirstPrefectureVisit {
            presentPrefectureIntro()
        } else {
            ceremony.isMunicipalityInvitationPresented = true
        }
    }

    /// 市区町村を記録すれば都道府県も訪問済みになる。県単独のデータは作らない。
    func recordFirstTown() {
        guard !viewModel.isBusy, viewModel.currentVisit != nil else { return }
        ceremony.isPrefectureIntroPresented = false
        preferredProgressPage = .municipalities
        saveVisit(trigger: .firstVisitInvitation)
    }

    func refreshLocation() {
        guard !viewModel.isBusy else { return }
        camera.focusTask?.cancel()
        // 取り直すと現在地そのものが変わりうるため、前の場所への「更新済み」を残さない。
        ceremony.rerecordConfirmation = nil
        actionTask = Task {
            await viewModel.refresh(municipalities: municipalities)
            guard !Task.isCancelled, let location = viewModel.currentLocation, selectedPlaceID == nil else { return }
            // 現在地の点だけでなく、今いる区域(都道府県の表示なら都道府県)全体が収まる縮尺で見せる。
            // 自分がどの区域のどのあたりにいるかが一目で分かるようにするため。
            if let municipality = viewModel.currentVisit?.municipality {
                requestAreaFocus(on: municipality, at: location.coordinate)
            } else {
                focusMap(on: location.coordinate)
            }
        }
    }

    /// 誘いシート(MunicipalityFirstVisitSheet)の「記録する」。初めての都道府県なら、記録する前に特別感のある確認シートを挟む。
    func handleSaveTap() {
        if isFirstPrefectureVisit {
            performAfterJapanIntro { presentPrefectureIntro() }
        } else {
            performAfterJapanIntro { saveVisit(trigger: .firstVisitInvitation) }
        }
    }

    /// フッターの「再記録」。`handleSaveTap`の前処理は再記録では常に素通りになるため挟まない。
    /// フッターは「日本」の儀式を済ませた後にしか出ない(performAfterJapanIntroは即実行になる)うえ、
    /// このボタンは訪問済みの場所でしか出ず、その都道府県も必ず記録済み(isFirstPrefectureVisitがfalse)なため。
    func handleRerecordTap() {
        guard matchesTravelTown else { return }
        saveVisit(trigger: .rerecordButton)
    }

    /// ピンを選んで、その詳細をシートで見ているか。シートを閉じるとピンの選択も外れ、そこで儀式・誘いを回収する
    /// (`handleExpansionChange`)。地図の横の欄に出しているときはシートが無く、ピンを選んだまま地図を見続けられるので、
    /// 選択中でも待たせない(待たせると、未訪問の場所を記録する唯一の入口である誘いがいつまでも出ない)。
    private var isReadingSelectedPlaceInSheet: Bool {
        selectedPlace != nil && !sheets.usesSidePanel
    }

    /// 現在地が初めての都道府県に変わったら、記録ボタンを待たずに真っ先にこのシートを見せる。
    /// ピン選択中や旅の記録を広げている最中、設定を開いている最中は、そちらの表示を優先して割り込まない。
    func handlePrefectureVisitChange() {
        guard !sheets.isSheetExpanded, !sheets.isSettingsPresented, !isReadingSelectedPlaceInSheet, isFirstPrefectureVisit, deferredMunicipality == nil else { return }
        performAfterJapanIntro { presentPrefectureIntro() }
    }

    /// 現在地が初めての市区町村に変わったら、記録ボタンを待たずに誘いのシートを見せる。
    /// 都道府県ごと初めての場合は、先にそちらの儀式(handlePrefectureVisitChange)を優先し、
    /// ここでは割り込まない(confirmPrefectureVisit側で確認後に改めてこの誘いへ繋げる)。
    /// `viewModel.currentVisit`はrefresh中と誘いシート経路のsave中に一旦nilへ戻ってから再設定される
    /// (再記録のsaveでは保存前の値を残すが、失敗・中断した場合はnilになる)ため、そのnilへの
    /// 変化でも`municipality.code`のonChangeは発火する。nilの間は「未訪問」と誤判定してしまう
    /// (isCurrentPlaceVisitedがfalseを返す)ため、currentVisitがある時だけ動くよう明示的に絞る。
    /// - Parameter pulsesFirst: 現在地の区域が変わったとき(onChange)だけtrue。未訪問の区域に入ったことを
    ///   先に地図の縁取りの脈打ちで見せ、終わってから誘う。脈打ちを見送った場合はすぐに戻るので、従来どおりすぐに誘う。
    ///   シートを折りたたんだ時の回収(handleExpansionChange)では脈打たず、すぐに誘う。
    func handleMunicipalityVisitChange(pulsesFirst: Bool = false) {
        guard !sheets.isSheetExpanded, !sheets.isSettingsPresented, !isReadingSelectedPlaceInSheet,
              let code = viewModel.currentVisit?.municipality.code,
              !isCurrentPlaceVisited, !isFirstPrefectureVisit, ceremony.deferredCode != code
        else { return }
        guard pulsesFirst else {
            performAfterJapanIntro { ceremony.isMunicipalityInvitationPresented = true }
            return
        }
        ceremony.arrivalTask?.cancel()
        ceremony.arrivalTask = Task {
            await areaEffect.playArrivalPulse(code: code) { puzzleStore.boundingRect(forMunicipality: code) }
            // 脈打ちの間に別の区域へ移っていれば、そちらの変化の処理に任せる。シートを広げた等で
            // 誘えなくなっていれば、改めて呼び直した先の条件で見送る(折りたたんだ時に回収される)。
            guard !Task.isCancelled, viewModel.currentVisit?.municipality.code == code else { return }
            handleMunicipalityVisitChange()
        }
    }

    /// 「日本を記録する」儀式の初回提示。初回の現在地取得(許可ダイアログへの応答を含む)が終わった後にだけ
    /// 呼ぶこと。応答前に出すと、OS標準の許可ダイアログとこの儀式シートが競合して提示され、
    /// どちらも正しく表示されない(内側のシートが出ず、空のシートだけ残る)ことがある。
    func presentJapanIntroIfNeeded() {
        guard isActive, !hasRecordedJapan, !ceremony.isJapanIntroPresented else { return }
        ceremony.introTask?.cancel()
        ceremony.introTask = Task {
            // 直前のシート提示アニメーション(またはOS標準の許可ダイアログ)と重ならないよう、
            // 他の儀式シート遷移と同じく一呼吸置く。
            try? await Task.sleep(for: .milliseconds(350))
            guard !Task.isCancelled, !hasRecordedJapan, !ceremony.isJapanIntroPresented else { return }
            // 日本は都道府県を束ねる単位なので、地図も都道府県の表示で迎える。カメラは現在地のまま動かさない
            // (今いる場所から旅が始まることを見せるため。`waitForMapToSettleBeforeJapanIntro`参照)。
            preferredProgressPage = .prefectures
            ceremony.isJapanIntroPresented = true
        }
    }

    /// 初めての都道府県の儀式を出す。記録するのは都道府県なので、地図を都道府県の表示にして県全体へ寄せ、
    /// 確定したときの塗りがはまる演出を県の単位で見せる。この後の市区町村の誘いでは市区町村の表示へ戻す
    /// (`confirmPrefectureVisit`)。初回は日本→都道府県→市区町村の順に記録するので、地図の単位もそれに合わせる。
    private func presentPrefectureIntro() {
        if let municipality = viewModel.currentVisit?.municipality, let location = viewModel.currentLocation {
            preferredProgressPage = .prefectures
            requestAreaFocus(on: municipality, at: location.coordinate, zoomingTo: .prefectures)
        }
        ceremony.isPrefectureIntroPresented = true
    }

    /// 都道府県・市区町村どちらの初訪問儀式よりも先に、「日本」を記録する儀式を一度だけ挟む。
    /// 既に記録済みなら`action`をそのまま実行し、まだなら`action`を預けておく。日本の儀式そのものは
    /// ここでは出さず、初回の現在地取得と地図の移動が終わった時点で出す(その前に地図を見せるため)。
    private func performAfterJapanIntro(_ action: @escaping () -> Void) {
        guard !hasRecordedJapan else {
            action()
            return
        }
        pendingAfterJapanIntro = action
    }

    /// 日本の儀式を確定したら、フラグを立ててフッターを出し、割り込む前に本来起ころうとしていた処理を続行する。
    /// 割り込んだ処理が無く、現在地もまだ解決できていなければ(取得の失敗など)、ここで取り直す。
    func confirmJapanIntro() {
        hasRecordedJapan = true
        ceremony.isJapanIntroPresented = false
        let action = pendingAfterJapanIntro
        pendingAfterJapanIntro = nil
        ceremony.transitionTask?.cancel()
        ceremony.transitionTask = Task {
            // フッターはフラグを立てた時点で現れる(isFooterVisible)。次の儀式シートは、直前の「日本」の
            // シートのdismissアニメーションと重ならないよう、一呼吸置いてから出す。
            try? await Task.sleep(for: .milliseconds(350))
            guard !Task.isCancelled else { return }
            if let action {
                action()
            } else if viewModel.currentVisit == nil, viewModel.locationIssue == nil {
                refreshLocation()
            }
        }
    }

    /// 都道府県の記録と市区町村の記録は完全に独立している。ここでは都道府県だけを記録し、
    /// 現在地の市区町村自体は(この後改めて街の記録ボタンを押すまで)保存しない。
    /// 都道府県ごと初めての場合、市区町村も必ず未訪問なので、確認直後にその誘いのシートへ繋げる。
    func confirmPrefectureVisit() {
        ceremony.isPrefectureIntroPresented = false
        guard let municipality = viewModel.currentVisit?.municipality else { return }
        let code = municipality.prefectureCode
        var placementPlan: MapAreaPlacementPlan?
        if !visitedPrefectures.contains(where: { $0.code == code }) {
            // 記録前後の段階は、保存がまだ反映されていない今の集計(summary)から求める。
            let request = prefecturePlacementRequest(for: municipality)
            // 保存で@Queryが反映されて先に塗りが変わらないよう、演出が始まるまで記録前の見た目に保つ。
            areaEffect.beginRecording(recordingEmphasis(for: municipality))
            modelContext.insert(VisitedPrefecture(code: code, name: municipality.prefectureName))
            do {
                try modelContext.save()
                // 保存できた時だけ演出と触覚を出す。失敗して巻き戻した記録を「記録できた」と体で伝えないため。
                // 触覚は儀式シートの中ではなく演出側で鳴らす(シートは記録と同時に閉じるため、中に付けると
                // 閉じる途中で取り除かれて鳴らないことがある)。
                placementPlan = MapAreaPlacementPolicy().plan(for: request)
            } catch {
                modelContext.rollback()
                areaEffect.cancelRecording()
            }
        }
        ceremony.transitionTask?.cancel()
        ceremony.transitionTask = Task {
            if let placementPlan {
                // 都道府県の表示では、塗りがはまるのを見届けてから次の誘いに繋げる。演出を省く場合も、
                // 直前のシートのdismissアニメーションと重ならない一呼吸(350ms)を置いてから戻ってくる。
                await areaEffect.play(placementPlan, cameraArrival: nil)
            } else {
                // 直前のシートのdismissアニメーションと重ならないよう、一呼吸置いてから次の儀式に繋げる。
                try? await Task.sleep(for: .milliseconds(350))
            }
            guard !Task.isCancelled, !isCurrentPlaceVisited else { return }
            // 次に記録するのは市区町村なので、地図を市区町村の表示にして区域全体へ寄せてから誘う。
            if let location = viewModel.currentLocation, selectedPlaceID == nil {
                preferredProgressPage = .municipalities
                requestAreaFocus(on: municipality, at: location.coordinate, zoomingTo: .municipalities)
            }
            ceremony.isMunicipalityInvitationPresented = true
        }
    }

    private func saveVisit(trigger: MapVisitSaveTrigger) {
        guard !viewModel.isBusy else { return }
        // 誘いシートからの記録は、保存の完了(位置の取得に数秒かかる)を待たず、押した時点で記録する区域全体へ
        // 寄せ始める。完了した瞬間に区域全体が見えていて、そこでピースがはまる様子を見届けられるようにするため。
        // 再記録は同じ場所で行うことが多く区域を見せ直す意味が薄いので、従来どおり完了後に現在地へ寄せる。
        let recordingMunicipality = trigger == .firstVisitInvitation ? viewModel.currentVisit?.municipality : nil
        var focusArrival: ContinuousClock.Instant?
        if let recordingMunicipality {
            // 押してから演出が始まるまでは「記録中」として、区域を記録前の見た目に保つ。
            areaEffect.beginRecording(recordingEmphasis(for: recordingMunicipality))
            if let location = viewModel.currentLocation, selectedPlaceID == nil {
                focusArrival = focusMap(onAreaOf: recordingMunicipality, at: location.coordinate)
            }
        }
        let initialCameraArrival = focusArrival
        actionTask = Task {
            var cameraArrival = initialCameraArrival
            let result = await viewModel.save(municipalities: municipalities, context: modelContext, trigger: trigger)
            // saveの完了(operationが.idleに戻る)と同じMainActorの処理の続きで判定する。onChangeで受けると
            // その間に描画が1回挟まり、再記録ボタンが一瞬「再記録」に戻ってから「更新済み」になるため。
            // 演出の材料(記録前後の都道府県の段階)も、summaryが保存を反映する前のここで集める。
            guard !Task.isCancelled else { return }
            var request: MapAreaPlacementRequest?
            if let result {
                request = placementRequest(for: result)
                handleSaveCompletion(result, trigger: trigger)
            }
            if let location = viewModel.currentLocation, selectedPlaceID == nil {
                if let recordingMunicipality {
                    // 押した時と別の区域で保存された(移動しながら押した等)ときだけ、保存した区域へ寄せ直す。
                    // 保存に失敗した場合は、押した時に寄せた区域(現在地を含む)のまま動かさない。
                    if let savedMunicipality = viewModel.currentVisit?.municipality,
                       savedMunicipality.code != recordingMunicipality.code {
                        cameraArrival = focusMap(onAreaOf: savedMunicipality, at: location.coordinate)
                    }
                } else {
                    cameraArrival = focusMap(on: location.coordinate)
                }
            }
            guard let request, let plan = MapAreaPlacementPolicy().plan(for: request) else {
                // 更新・保存失敗・中断では演出を作らない(記録中の見た目も取り除く)。
                areaEffect.cancelRecording()
                return
            }
            // 演出が終わってからお祝いシートを出す。演出を省く場合も、演出側が直前のシート(誘い)の
            // dismissアニメーションと重ならない一呼吸(350ms)を置いてから戻ってくる(重なるとUIKit側で
            // 提示が正しく反映されないことがある)。演出が途中で取り消されても戻ってくるので、シートは必ず出る。
            await areaEffect.play(plan, cameraArrival: cameraArrival)
            guard !Task.isCancelled else { return }
            ceremony.isMunicipalityCelebrationPresented = true
        }
    }

    /// 記録ボタンを押してから演出が始まるまでの見た目。
    private func recordingEmphasis(for municipality: Municipality) -> MunicipalityEmphasis {
        MapAreaPlacementPolicy().recordingEmphasis(
            municipalityCode: municipality.code,
            prefectureCode: municipality.prefectureCode,
            isPrefectureDisplay: progressPage == .prefectures,
            prefectureLevel: prefectureExploration(code: municipality.prefectureCode).map { PrefectureConquestLevel($0) }
                ?? .unvisited
        )
    }

    /// 市区町村を保存した直後の画面の状態から、演出を決めるための材料を集める。
    /// 記録前後の都道府県の段階は、保存がまだ反映されていない集計(summary)に今回の記録を足して求めるため、
    /// saveの完了と同じMainActorの処理の続きで呼ぶこと(summaryの更新はonChange経由で、描画を1回挟んだ後になる)。
    private func placementRequest(for result: MapVisitResult) -> MapAreaPlacementRequest? {
        guard let municipality = viewModel.currentVisit?.municipality else { return nil }
        let prefecture = prefectureExploration(code: municipality.prefectureCode)
        let previousLevel = prefecture.map { PrefectureConquestLevel($0) } ?? .unvisited
        let level = prefecture.map { PrefectureConquestLevel.afterRecording(municipalityCode: municipality.code, in: $0) }
            ?? previousLevel
        return placementRequest(
            record: .municipality(result.kind), municipality: municipality, previousLevel: previousLevel, level: level
        )
    }

    /// 都道府県単独の記録を保存する直前の画面の状態から、演出を決めるための材料を集める。
    private func prefecturePlacementRequest(for municipality: Municipality) -> MapAreaPlacementRequest {
        let prefecture = prefectureExploration(code: municipality.prefectureCode)
        let previousLevel = prefecture.map { PrefectureConquestLevel($0) } ?? .unvisited
        let level = prefecture.map { PrefectureConquestLevel.afterRecordingPrefecture($0) } ?? .started
        return placementRequest(record: .prefecture, municipality: municipality, previousLevel: previousLevel, level: level)
    }

    private func placementRequest(
        record: MapAreaRecord,
        municipality: Municipality,
        previousLevel: PrefectureConquestLevel,
        level: PrefectureConquestLevel
    ) -> MapAreaPlacementRequest {
        let isPrefectureDisplay = progressPage == .prefectures
        let loadedRect = isPrefectureDisplay
            ? puzzleStore.boundingRect(forPrefecture: municipality.prefectureCode)
            : puzzleStore.boundingRect(forMunicipality: municipality.code)
        return MapAreaPlacementRequest(
            record: record,
            municipalityCode: municipality.code,
            prefectureCode: municipality.prefectureCode,
            isPrefectureDisplay: isPrefectureDisplay,
            previousPrefectureLevel: previousLevel,
            prefectureLevel: level,
            reduceMotion: reduceMotion,
            isSheetExpanded: sheets.isSheetExpanded,
            hasSelectedPlace: selectedPlaceID != nil,
            isBoundaryLoaded: loadedRect != nil
        )
    }

    private func prefectureExploration(code: String) -> PrefectureExploration? {
        summary.prefectures.first { $0.code == code }
    }

    /// 保存完了時の見せ方を、完了した時点のシート・ピン選択の状態で決める。初訪問・節目(.none)は
    /// `saveVisit`が地図の演出を待ってから儀式シートを出すので、ここでは何もしない。
    private func handleSaveCompletion(_ result: MapVisitResult, trigger: MapVisitSaveTrigger) {
        let feedback = MapVisitFeedbackPolicy().updateFeedback(
            for: result.kind,
            trigger: trigger,
            isSheetExpanded: sheets.isSheetExpanded,
            hasSelectedPlace: selectedPlace != nil
        )
        switch feedback {
        case .none:
            return
        case .inlineConfirmation:
            // 更新なので記録は既に存在し、同じSavedPlaceが上書きされている(persistentModelIDは変わらない)。
            // 見つからないことは想定していないが、その場合はボタンを「再記録」へ直接戻し、読み上げだけ行う。
            if let code = viewModel.currentVisit?.municipality.code,
               let place = savedPlaces.first(where: { $0.municipality?.code == code }) {
                ceremony.rerecordConfirmation = MapRerecordConfirmation(
                    placeID: place.persistentModelID, placeName: place.displayName
                )
            }
            announceVisitUpdate(result)
        case .announcementOnly:
            announceVisitUpdate(result)
        }
    }

    /// 更新は画面の表示だけでは(シートを広げている等で)目に入らないことがあるため、完了時に1回だけ読み上げる。
    private func announceVisitUpdate(_ result: MapVisitResult) {
        AccessibilityNotification.Announcement("\(result.municipalityName)の訪問記録を更新しました").post()
    }
}
