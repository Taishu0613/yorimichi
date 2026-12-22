import MapKit
import SwiftData
import SwiftUI

extension MapScreen {
    /// SwiftUIのMapからは地図タイルの描画完了を受け取れないため、カメラの移動完了からこれだけ置いて
    /// 「現在地周辺の地図が読み込まれた」とみなし、「日本」の儀式を出す。
    /// 初回の許可直後は地球儀の視点から現在地まで一気に移動して3D地図の読み込みが集中するため、
    /// 短くすると読み込み中の地図の上でシートの演出が重なって重くなる。
    private static let mapSettleDelay: Duration = .milliseconds(500)
    /// カメラの移動完了が通知されない場合(既に同じ位置を表示していて移動が起きない等)でも、
    /// 「日本」の儀式を必ず出すための待ち時間の上限。
    private static let cameraSettleTimeout: Duration = .seconds(3)
    /// 現在地へ地図を寄せる時の表示範囲(縦横のメートル)。
    private static let focusSpanMeters: CLLocationDistance = 1_200
    /// 記録する区域全体へ地図を寄せるカメラアニメーションの長さ。区域全体まで引くと移動量が大きくなるため、
    /// 現在地へ寄せる移動(`focusAnimationDuration`)より少し長くして急に感じないようにする。
    private static let areaFocusAnimationDuration: TimeInterval = 0.5
    /// 県の形が読み込めなかった時に、記録した場所を中心に見せる範囲(縦横のメートル)。
    static let prefectureFallbackSpanMeters: CLLocationDistance = 100_000
    /// カメラの移動完了が「現在地への移動」によるものかを判定する許容距離。
    /// Mapは上側のセーフエリアをヘッダー分広げているため、カメラが現在地を中心に合わせても
    /// `context.region.center`とは百数十mずれうる(未計測)。狭い許容距離だと判定を外してタイムアウトまで
    /// 待たされるため、表示範囲の半分まで許容する。初期表示の地球儀視点は数千km離れているので区別できる。
    private static var cameraArrivalTolerance: CLLocationDistance { focusSpanMeters / 2 }

    /// 起動直後の現在地は、ヘッダーのページによらず市区町村ページで寄せる縮尺(市区町村全体が収まる範囲)で見せる。
    /// 座標が分かった時点の`focusMap(on:)`は住所の確認を待たないための仮の寄せ方で、市区町村が分かったらここで寄せ直す。
    /// 待つ間にユーザーが地図を動かした・ピンを選んだ場合は、その操作を優先して寄せ直さない。
    func focusLaunchMapOnCurrentMunicipality() {
        guard !camera.cameraPosition.positionedByUser, selectedPlaceID == nil,
              let municipality = viewModel.currentVisit?.municipality,
              let location = viewModel.currentLocation
        else { return }
        requestAreaFocus(on: municipality, at: location.coordinate, zoomingTo: .municipalities)
    }

    func requestCurrentAreaFocus(_ municipality: Municipality) {
        if let travel = mapTravel, travel.place?.matchesTown(municipality.code) == true,
           let coordinate = travel.confirmedCoordinate {
            requestAreaFocus(on: municipality, at: coordinate)
        } else if viewModel.currentVisit?.municipality.code == municipality.code, let location = viewModel.currentLocation {
            requestAreaFocus(on: municipality, at: location.coordinate)
        }
    }

    /// 区域全体の範囲を(まだ無ければ)読み込んでから、その区域へ地図を寄せる。
    /// `zoomPage`は寄せる単位。省略時は表示中のページに合わせる(起動直後だけ市区町村を指定する)。
    /// 読み込みを待つ間に表示の切り替えやピンの選択が変わったら、古い依頼なので寄せない。
    func requestAreaFocus(
        on municipality: Municipality, at coordinate: CLLocationCoordinate2D, zoomingTo zoomPage: MapProgressPage? = nil
    ) {
        camera.focusTask?.cancel()
        let requestedPage = progressPage
        let focusPage = zoomPage ?? requestedPage
        let requestedSelection = selectedPlaceID
        let gateRequest = camera.areaFocusGate.beginPreparing()
        camera.focusTask = Task {
            switch focusPage {
            case .municipalities:
                await puzzleStore.prepareFocusRect(forMunicipality: municipality.code, prefectureCode: municipality.prefectureCode)
            case .prefectures:
                await puzzleStore.prepareFocusRect(forPrefecture: municipality.prefectureCode)
            }
            guard !Task.isCancelled, requestedPage == progressPage, requestedSelection == selectedPlaceID else {
                // 寄せないなら、準備中に止まった範囲でピースを読み込む(古い範囲のまま残さない)。
                showPuzzleRegion(camera.areaFocusGate.finishPreparing(gateRequest, didMoveCamera: false))
                return
            }
            let arrival = focusMap(onAreaOf: municipality, at: coordinate, page: focusPage)
            _ = camera.areaFocusGate.finishPreparing(gateRequest, didMoveCamera: true)
            // すでにその範囲を表示していてカメラが動かなければ、止まった通知が来ない。移動が終わるころに、
            // 通知が来なかった分だけ準備中に止まった範囲で読み込む(取り消されたときもここで読み込む)。
            try? await Task.sleep(until: arrival + Self.areaFocusSettleGrace)
            showPuzzleRegion(camera.areaFocusGate.takePending())
        }
    }

    /// 寄せる移動が終わってから、止まった通知を待つ余裕。
    private static let areaFocusSettleGrace: Duration = .milliseconds(300)

    /// `MapAreaFocusGate`が預かっていた範囲でピースを読み込む。nilなら何もしない。
    private func showPuzzleRegion(_ pending: MapAreaFocusGate.PendingRegion?) {
        guard let pending else { return }
        puzzleStore.showRegion(pending.region, scale: pending.scale)
    }

    func moveCamera(to position: MapCameraPosition) {
        withAnimation(reduceMotion ? nil : .easeInOut(duration: Self.areaFocusAnimationDuration)) {
            camera.cameraPosition = position
        }
        _ = noteCameraMove(duration: Self.areaFocusAnimationDuration)
    }

    /// 地図が現在地へ移動し終えたら「日本」の儀式を出すよう待ち合わせる。移動完了は`handleCameraSettled`で
    /// 受け取るが、通知が来ない場合に備えて上限時間を過ぎたら待たずに出す。
    func waitForMapToSettleBeforeJapanIntro(at coordinate: CLLocationCoordinate2D) {
        guard !hasRecordedJapan else { return }
        camera.introWait?.cancel()
        camera.japanIntroCameraTarget = coordinate
        camera.introWait = Task {
            do { try await Task.sleep(for: Self.cameraSettleTimeout) } catch { return }
            guard camera.japanIntroCameraTarget != nil else { return }
            camera.japanIntroCameraTarget = nil
            presentJapanIntroIfNeeded()
        }
    }

    /// 都道府県ページのままユーザーが市区町村の縮尺まで拡大したら、市区町村ページ(パズル表示)に切り替える。
    ///
    /// アプリが動かしたカメラ(現在地・区域へ寄せる移動)では切り替えない。起動直後の現在地への寄せ(1,200m四方)で
    /// 毎回市区町村ページになり、ユーザーが選んだ都道府県ページが保てなくなるため。
    /// `positionedByUser`は、ユーザーの操作でカメラが動いたときにMapが`camera.cameraPosition`へ書き戻す値。
    /// ヘッダーの切り替え操作(`progressPageBinding`)と違ってカメラは寄せ直さない。ユーザーが自分で合わせた縮尺を崩さないため。
    func switchToMunicipalityPageIfZoomedIn(scale: BoundaryMapScale) {
        guard camera.cameraPosition.positionedByUser,
              progressPage == .prefectures,
              // 都道府県が分からない間は市区町村ページを出せない(`progressPage`参照)。
              headerPrefecture != nil,
              MapProgressPageZoomPolicy.shouldSwitchToMunicipalities(visibleWidthMeters: scale.visibleWidthMeters)
        else { return }
        // 待っている区域への寄せ(都道府県全体へ引く移動)が後から走ると、ユーザーが寄せた縮尺を崩すため取り消す。
        camera.focusTask?.cancel()
        preferredProgressPage = .municipalities
    }

    func handleCameraSettled(at center: CLLocationCoordinate2D) {
        guard let target = camera.japanIntroCameraTarget else { return }
        let distance = CLLocation(latitude: center.latitude, longitude: center.longitude)
            .distance(from: CLLocation(latitude: target.latitude, longitude: target.longitude))
        // 現在地へ動かす前のカメラ(初期表示)が止まった通知は無視し、現在地に着いた時だけ扱う。
        guard distance <= Self.cameraArrivalTolerance else { return }
        camera.japanIntroCameraTarget = nil
        camera.introWait?.cancel()
        camera.introWait = Task {
            do { try await Task.sleep(for: Self.mapSettleDelay) } catch { return }
            presentJapanIntroIfNeeded()
        }
    }

    /// 現在地などの地点へ地図を寄せ、移動が終わる予定の時刻を返す。
    @discardableResult
    func focusMap(on coordinate: CLLocationCoordinate2D) -> ContinuousClock.Instant {
        withAnimation(reduceMotion ? nil : .easeInOut(duration: Self.focusAnimationDuration)) {
            camera.cameraPosition = .region(MKCoordinateRegion(
                center: coordinate, latitudinalMeters: Self.focusSpanMeters, longitudinalMeters: Self.focusSpanMeters
            ))
        }
        return noteCameraMove(duration: Self.focusAnimationDuration)
    }

    /// 区域全体(都道府県の表示なら都道府県全体)へ地図を寄せ、移動が終わる予定の時刻を返す。
    /// 記録する時・現在地ボタン・ピンの選択・表示の切り替え・起動直後の現在地で使う。
    /// `page`は寄せる単位。省略時は表示中のページに合わせる。
    /// 区域の形がまだ読み込まれていなければ(今の表示範囲から遠い等)、従来どおり現在地を中心に寄せる。
    @discardableResult
    func focusMap(
        onAreaOf municipality: Municipality, at coordinate: CLLocationCoordinate2D, page: MapProgressPage? = nil
    ) -> ContinuousClock.Instant {
        let areaRect = switch page ?? progressPage {
        case .municipalities: puzzleStore.focusRect(forMunicipality: municipality.code, containing: coordinate)
        case .prefectures: puzzleStore.focusRect(forPrefecture: municipality.prefectureCode, containing: coordinate)
        }
        // 縮尺の変化が大きいほど長く動かす。一定の長さだと県全体まで引く移動が一瞬で終わり、
        // 「パッと切り替わった」ように見えるため(`MapCameraMoveDuration`参照)。
        let duration = areaRect.map { MapCameraMoveDuration.duration(from: camera.visibleMapRect, to: $0) }
            ?? Self.areaFocusAnimationDuration
        withAnimation(reduceMotion ? nil : .easeInOut(duration: duration)) {
            if let areaRect {
                // `.rect`も`.region`と同じく、safeAreaPaddingで空けた下側(シートの分)を避けて矩形を収める
                // (iOS 26のシミュレータで、下に300pt空けると矩形が残りの範囲の中央に収まることを実測)。
                // そのため矩形の下側を広げる補正はしていない。
                camera.cameraPosition = .rect(areaRect)
            } else {
                camera.cameraPosition = .region(MKCoordinateRegion(
                    center: coordinate, latitudinalMeters: Self.focusSpanMeters, longitudinalMeters: Self.focusSpanMeters
                ))
            }
        }
        return noteCameraMove(duration: duration)
    }

    /// アプリが地図を動かし始めたことを演出側に伝える。移動が終わるまで脈打ちを始めないようにするため。
    private func noteCameraMove(duration: TimeInterval) -> ContinuousClock.Instant {
        let arrival = ContinuousClock.now + (reduceMotion ? .zero : .seconds(duration))
        areaEffect.noteCameraMove(arrivingAt: arrival)
        return arrival
    }
}
