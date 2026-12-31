import MapKit
import SwiftData
import SwiftUI

extension MapScreen {
    /// 区域名の吹き出しを出しておく長さ。名前を読むには足り、地図を見る邪魔にならない程度。
    private static let pressedAreaNameDuration: Duration = .seconds(3)

    /// 地図の長押しの各段階を受け取る。
    /// - 長押しが成立したら、その場所の区域(市区町村ページなら市区町村、全国ページなら都道府県)を名前と一緒に浮かせる。
    ///   市区町村ページでは見ている縮尺の単位から始め(`AreaPressLevels`)、押し続ければ一段ずつ指の下の区域へ降りる
    ///   (都道府県 → 政令指定都市・東京23区 → 区・市区町村、1.8.0 (31))。
    ///   区域の外(海など)を長押ししたら、出ている吹き出しを消すだけにする。
    /// - 浮かせたまま上へスワイプして指を離したら、その区域の詳細を開く。ピンを出していなくても区域から詳細へ行けるようにするため。
    /// - 上へ払わずに離したら、これまでどおり名前の吹き出しを少しの間だけ残す。
    func handleMapLongPress(_ event: MapLongPressGesture.Event, proxy: MapProxy) {
        switch event {
        case .began(let position):
            liftArea(at: position, proxy: proxy)
        case .moved(let translation):
            areaLift.move(by: translation)
            // 動かし始めたら上へ払う操作とみなし、下の段への切り替えはやめる(払っている最中に形が変わらないように)。
            if !DesignatedCityPressPolicy.isHoldingStill(translation) {
                areaNarrowingTask?.cancel()
            }
        case .ended(let translation):
            areaNarrowingTask?.cancel()
            recordHiddenGesture()
            // 詳細を開くときは地図をその区域へ寄せるので、形は戻さずにその場で消す。
            let opensDetail = MapAreaLiftSwipe.opensDetail(after: translation)
            guard let liftedArea = dropLiftedArea(returnsToPlace: !opensDetail) else { return }
            if opensDetail {
                laterTipGate.markDone(.swipeUp)
                openDetail(of: liftedArea)
            } else {
                showPressedAreaName(liftedArea.area)
            }
        case .cancelled:
            areaNarrowingTask?.cancel()
            recordHiddenGesture()
            dropLiftedArea(returnsToPlace: true)
        }
    }

    /// 今の長押しでどこまで降りたかを、かくし技、みっけ！の段に反映する。押している最中に知らせが出て
    /// 邪魔をしないよう、指を離したときにまとめて反映する。段は下げない。
    private func recordHiddenGesture() {
        let level = HiddenGestureProgress.level(reaching: currentPressLiftedKinds)
        currentPressLiftedKinds = []
        if level > hiddenGestureLevel {
            hiddenGestureLevel = level
        }
    }

    private func liftArea(at position: CGPoint, proxy: MapProxy) {
        pressedAreaNameHideTask?.cancel()
        areaNarrowingTask?.cancel()
        pressedAreaName = nil
        currentPressLiftedKinds = []
        guard let coordinate = proxy.convert(position, from: .local),
              let boundary = puzzleStore.area(at: coordinate) else { return }
        guard progressPage == .municipalities else {
            lift(boundary, as: .prefecture, at: coordinate, position: position, proxy: proxy)
            return
        }
        let levels = pressedAreaLevels(of: boundary)
        guard let first = levels.first else { return }
        lift(first.boundary, as: first.kind, at: coordinate, position: position, proxy: proxy)
        stepDownWhileHolding(through: levels, at: coordinate, position: position, proxy: proxy)
    }

    /// 市区町村ページで長押しした区域`boundary`から、浮かせる段を浮かせる順に並べる(`AreaPressLevels`、1.8.0 (31))。
    /// 県の形を読み込んでいない(県から始める縮尺の手前で地図が止まった)ときは県を飛ばす。最後は必ず`boundary`そのもの。
    private func pressedAreaLevels(of boundary: AdministrativeBoundary) -> [(boundary: AdministrativeBoundary, kind: LiftedArea.Kind)] {
        let city = puzzleStore.designatedCity(ofWard: boundary)
        let cityFitsOnScreen = city.flatMap { city in
            camera.visibleMapRect.map { visibleRect in
                DesignatedCityPressPolicy.selectsWholeCity(
                    cityRect: DesignatedCityPressPolicy.mapRect(of: city.polygons), visibleRect: visibleRect
                )
            }
        } ?? false
        let visibleWidthMeters = camera.visibleMapRect.flatMap {
            BoundaryMapScale(visibleRect: $0, mapWidthPoints: camera.mapWidth)?.visibleWidthMeters
        }
        let kinds = AreaPressLevels.levels(
            visibleWidthMeters: visibleWidthMeters, isInCity: city != nil, cityFitsOnScreen: cityFitsOnScreen
        )
        return kinds.compactMap { kind in
            switch kind {
            case .prefecture: puzzleStore.prefecture(code: boundary.prefectureCode).map { ($0, kind) }
            case .designatedCity: city.map { ($0, kind) }
            case .municipality: (boundary, kind)
            }
        }
    }

    private func lift(
        _ boundary: AdministrativeBoundary, as kind: LiftedArea.Kind,
        at coordinate: CLLocationCoordinate2D, position: CGPoint, proxy: MapProxy
    ) {
        areaLift.lift(liftedArea(of: boundary, as: kind, at: coordinate, position: position, proxy: proxy))
        currentPressLiftedKinds.append(kind)
    }

    func liftedArea(
        of boundary: AdministrativeBoundary, as kind: LiftedArea.Kind,
        at coordinate: CLLocationCoordinate2D, position: CGPoint, proxy: MapProxy
    ) -> LiftedArea {
        // 浮かせている間は地図を止めるので、形は浮かせた瞬間に一度だけ画面の座標へ写せばよい。
        // 東京都は遠い島を除いた本土だけにする(`LiftedAreaIslands`)。
        let polygons = LiftedAreaIslands.polygonsToLift(of: boundary, as: kind, pressedAt: coordinate)
        let outline = LiftedAreaOutline.path(for: polygons) { proxy.convert($0, to: .local) }
        return LiftedArea(
            area: PressedAreaName(code: boundary.code, name: boundary.name, coordinate: coordinate),
            kind: kind,
            isVisited: isAreaVisited(boundary.code),
            outline: outline,
            tone: liftedAreaTone(code: boundary.code, as: kind),
            pressLocation: position,
            visibleArea: unobscuredMapArea(proxy: proxy)
        )
    }

    /// 浮かせる区域の、地図での塗り分け(1.8.0 (32))。浮かせた形を地図と同じ色で描くのに使う(`LiftedAreaLook`)。
    /// 都道府県はどちらのページで浮かせても制覇率の段階の色にする。
    private func liftedAreaTone(code: String, as kind: LiftedArea.Kind) -> LiftedAreaTone {
        switch kind {
        case .prefecture:
            let prefecture = summary.prefectures.first { $0.code == code }
            return .prefecture(prefecture.map { PrefectureConquestLevel($0) } ?? .unvisited)
        case .designatedCity:
            return .city(
                isTokyoSpecialWards: code == TokyoSpecialWards.key,
                isCompleted: designatedCity(key: code)?.isComplete ?? false
            )
        case .municipality:
            // 地図で外周の中を薄い青で塗っている(区を1つでも訪れた)政令指定都市の区。
            return LiftedAreaTone.municipality(
                code: code, visitedCodes: visitedMunicipalityCodes, visitedCityWardCodes: mapColors.visitedCityWards
            )
        }
    }

    /// ヘッダーやシート・フッターに隠れていない地図の範囲(地図のビューの座標)。浮かせた形はこの中央へ運ぶ。
    /// カメラの表示範囲(`camera.visibleMapRect`、セーフエリアを除いた範囲)の角を画面へ写して求める。
    /// 区域の形と同じ`MapProxy`で写すので、地図がステータスバーの裏まで広がっていても座標がずれない。
    private func unobscuredMapArea(proxy: MapProxy) -> CGRect {
        guard let rect = camera.visibleMapRect,
              let topLeft = proxy.convert(MKMapPoint(x: rect.minX, y: rect.minY).coordinate, to: .local),
              let bottomRight = proxy.convert(MKMapPoint(x: rect.maxX, y: rect.maxY).coordinate, to: .local)
        else {
            // 地図が一度も止まっていない(表示範囲がまだ無い)ときは、地図の高さとヘッダー・下の余白から見積もる。
            return CGRect(
                x: 0, y: camera.headerOverlayHeight,
                width: camera.mapWidth, height: max(0, camera.mapHeight - camera.headerOverlayHeight - mapBottomInset)
            )
        }
        return CGRect(x: topLeft.x, y: topLeft.y, width: bottomRight.x - topLeft.x, height: bottomRight.y - topLeft.y)
    }

    /// 浮かせたあと、指を動かさずに押し続けたら、`DesignatedCityPressPolicy.narrowingDelay`ごとに一段ずつ下の段
    /// (`levels`の次)へ切り替える。引いたままでも区・市区町村を選べるようにするため。切り替わるたびに触覚が起き、
    /// 上の段の形が下の段へ向かって大きくなりながら中の境が浮かび、下の段だけが残る(`LiftedAreaNarrowing`、1.8.0 (30))。
    /// 動きを減らす設定では下の段をそのまま浮かせる。
    private func stepDownWhileHolding(
        through levels: [(boundary: AdministrativeBoundary, kind: LiftedArea.Kind)],
        at coordinate: CLLocationCoordinate2D, position: CGPoint, proxy: MapProxy
    ) {
        guard levels.count > 1 else { return }
        areaNarrowingTask = Task {
            for (upper, lower) in zip(levels, levels.dropFirst()) {
                try? await Task.sleep(for: DesignatedCityPressPolicy.narrowingDelay)
                // 離した・払い始めた・別の場所を押し直したら、そこで止める。
                guard !Task.isCancelled, areaLift.liftedArea?.area.code == upper.boundary.code,
                      DesignatedCityPressPolicy.isHoldingStill(areaLift.translation) else { return }
                // 下の段も、浮かせた形はいつもの大きさで見せる(`LiftedAreaPlacement.displaySide`)。
                let lowerArea = liftedArea(of: lower.boundary, as: lower.kind, at: coordinate, position: position, proxy: proxy)
                if reduceMotion {
                    areaLift.lift(lowerArea)
                } else {
                    let innerLines = LiftedAreaOutline.path(for: innerPolygons(of: upper, at: coordinate)) {
                        proxy.convert($0, to: .local)
                    }
                    areaLift.narrow(to: lowerArea, wardLines: innerLines)
                }
                currentPressLiftedKinds.append(lower.kind)
            }
        }
    }

    /// 上の段の区域の中の境(下の段へ切り替える演出で浮かび上がらせる線)。県なら県の中の市区町村、市(23区)なら区。
    /// 浮かせた県が東京都の本土だけのときは、離れた島の町村の線は描かない(本土の形の外に線が浮かないように)。
    private func innerPolygons(
        of upper: (boundary: AdministrativeBoundary, kind: LiftedArea.Kind), at coordinate: CLLocationCoordinate2D
    ) -> [BoundaryPolygon] {
        switch upper.kind {
        case .prefecture:
            let liftedBoxes = LiftedAreaIslands.polygonsToLift(of: upper.boundary, as: .prefecture, pressedAt: coordinate)
                .map(\.boundingBox)
            return puzzleStore.municipalities(inPrefecture: upper.boundary.code)
                .flatMap(\.polygons)
                .filter { polygon in liftedBoxes.contains { $0.intersects(polygon.boundingBox) } }
        case .designatedCity:
            guard let ward = puzzleStore.area(at: coordinate) else { return [] }
            return puzzleStore.wards(inSameCityAs: ward).flatMap(\.polygons)
        case .municipality:
            return []
        }
    }

    @discardableResult
    private func dropLiftedArea(returnsToPlace: Bool) -> LiftedArea? {
        withAnimation(reduceMotion ? nil : .easeOut(duration: 0.2)) {
            areaLift.drop(returnsToPlace: returnsToPlace)
        }
    }

    /// 指を離した後、区域名の吹き出しを少しの間だけ出す。ピンを選んだら`handleSelectionChange`で消す。
    private func showPressedAreaName(_ areaName: PressedAreaName) {
        pressedAreaNameHideTask?.cancel()
        pressedAreaName = areaName
        pressedAreaNameHideTask = Task {
            try? await Task.sleep(for: Self.pressedAreaNameDuration)
            // 取り消し(次の長押し)なら、新しい吹き出しを消さないようここで止める。
            guard !Task.isCancelled else { return }
            pressedAreaName = nil
        }
    }

    /// 浮かせた区域の詳細を、ピンを選んだときと同じ中段のシートで開き、ピンと同じくその区域全体へ地図を寄せる。
    /// 市区町村なら市区町村の詳細、政令指定都市なら市の詳細(区の一覧)、都道府県ならその県の市区町村の一覧を開く。
    /// 東京23区まるごとは、23区の制覇率のページを開く(1.8.0 (32)。「戻る」で東京都の一覧へ行けるよう、県 → 東京23区と積む)。
    /// 政令指定都市の区の詳細は「戻る」で市の詳細へ行けるよう、県 → 市 → 区の順に積む。23区の区も県 → 東京23区 → 区。
    private func openDetail(of liftedArea: LiftedArea) {
        let area = liftedArea.area
        // 寄せる処理は市区町村を受け取る。県へ寄せるときに使うのは都道府県コードだけなので、その県の行を渡す。
        let focusMunicipality: Municipality?
        let focusPage: MapProgressPage
        let routes: [MapSheetRoute]
        switch liftedArea.kind {
        case .municipality:
            guard let municipality = municipalities.first(where: { $0.code == area.code }) else { return }

            routes = MapSheetRoute.longPressRoutes(
                for: municipality, designatedCityCode: designatedCity(containingWard: municipality.code)?.code
            )
            focusMunicipality = municipality
            focusPage = .municipalities
        case .designatedCity:
            guard let city = designatedCity(key: area.code) else { return }
            let prefectureName = summary.prefectures.first { $0.code == city.prefectureCode }?.name ?? ""
            if city.code == TokyoSpecialWards.key {
                routes = [.prefecture(code: city.prefectureCode, name: prefectureName), .tokyoSpecialWards]
            } else {
                routes = [.prefecture(code: city.prefectureCode, name: prefectureName), .designatedCityDetail(code: city.code)]
            }
            // 市まるごとは画面に収まるくらい引いているときだけ浮かぶので、地図は動かさない。
            focusMunicipality = nil
            focusPage = .municipalities
        case .prefecture:
            let name = summary.prefectures.first { $0.code == area.code }?.name ?? area.name
            routes = [.prefecture(code: area.code, name: name)]
            focusMunicipality = municipalities.first { $0.prefectureCode == area.code }
            focusPage = .prefectures
        }
        selectedPlaceID = nil
        sheets.sheetPath = routes
        presentSheet(at: .medium)
        // ピンを選んだときと同じく、その区域全体へ寄せる。
        if let focusMunicipality {
            requestAreaFocus(on: focusMunicipality, at: area.coordinate, zoomingTo: focusPage)
        }
    }

    /// 区が属する政令指定都市の訪問状況。政令指定都市の区でなければ(東京23区の区も)nil。
    /// 23区は都道府県のページの分類で、23区そのものの詳細を持たないため(1.8.0 (31))。
    func designatedCity(containingWard code: String) -> DesignatedCityExploration? {
        summary.prefectures.lazy.flatMap(\.designatedCities).first { city in city.wards.contains { $0.code == code } }
    }

    /// 地図の形のキー(`DesignatedCity.key`)から、政令指定都市の訪問状況を探す。
    /// `TokyoSpecialWards.key`なら23区まるごと(浮かせた23区が訪問済みか・東京都のページを開くのに使う)を返す。
    func designatedCity(key: String) -> DesignatedCityExploration? {
        if key == TokyoSpecialWards.key { return summary.tokyoSpecialWards }
        return summary.prefectures.lazy.flatMap(\.designatedCities).first {
            DesignatedCity.key(prefectureCode: $0.prefectureCode, cityName: $0.name) == key
        }
    }

    /// 吹き出しの区域が記録済みか。全国ページでは都道府県の制覇率の段階で、市区町村ページでは記録の有無で判断する。
    /// 市区町村ページで浮かせた都道府県(1.8.0 (31)。コードは2桁で、市区町村の5桁と見分けられる)は、県の訪問で判断する。
    func isAreaVisited(_ code: String) -> Bool {
        // 政令指定都市まるごと(キーは「23/名古屋市」の形)は、区を1つでも訪れていれば訪問済み。
        if let city = designatedCity(key: code) {
            return city.isVisited
        }
        if let prefectureConquestLevels {
            return (prefectureConquestLevels[code] ?? .unvisited) != .unvisited
        }
        if code.count == 2, let prefecture = summary.prefectures.first(where: { $0.code == code }) {
            return prefecture.isVisited
        }
        return visitedMunicipalityCodes.contains(code)
    }
}
