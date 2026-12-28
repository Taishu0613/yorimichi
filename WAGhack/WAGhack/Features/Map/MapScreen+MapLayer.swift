import MapKit
import SwiftData
import SwiftUI

extension MapScreen {
    /// 塗りつぶすピースの行政区域コード。政令指定都市は区のコードで記録されるため、区のピースがそのまま埋まる。
    var visitedMunicipalityCodes: Set<String> {
        progressSnapshot?.input.visitedCodes ?? []
    }

    /// ヘッダーに出す都道府県。ピンを選んでいればその都道府県、なければ現在地の都道府県。
    /// 誘いシートからの保存中は現在地が一旦nilになるため、記録しようとしている市区町村の都道府県を見せ続ける
    /// (`MapViewModel.municipalityBeingSaved`参照)。
    var headerPrefecture: PrefectureExploration? {
        let code = selectedPlace?.municipality?.prefectureCode ?? mapTravel?.place?.confirmedPrefecture
            ?? viewModel.currentVisit?.municipality.prefectureCode ?? viewModel.municipalityBeingSaved?.prefectureCode
        return summary.prefectures.first { $0.code == code }
    }

    /// 実際に表示するページ。都道府県が不明な間(起動直後の現在地取得中など)は市区町村ページが無いので
    /// 全国ページを見せる。保存済みの選択は書き換えないので、都道府県が分かり次第そちらへ戻る。
    var progressPage: MapProgressPage {
        headerPrefecture == nil ? .prefectures : preferredProgressPage
    }

    /// ヘッダーの切り替え操作は、表示中のページではなく保存する選択へ書き込む。
    private var progressPageBinding: Binding<MapProgressPage> {
        Binding(
            get: { progressPage },
            set: { page in
                preferredProgressPage = page
                camera.focusTask?.cancel()
                // 切り替えた先の単位(市区町村/都道府県)全体が収まる縮尺へ寄せ直す。
                // ピンを選んでいればそのピンの区域、そうでなければ現在地の区域を基準にする(ヘッダーの表示と同じ基準)。
                if let selectedPlace, let municipality = selectedPlace.municipality {
                    requestAreaFocus(on: municipality, at: selectedPlace.coordinate)
                } else if selectedPlaceID == nil, let code = mapTravel?.place?.guide?.code,
                          let town = municipalities.first(where: { $0.code == code }) {
                    requestCurrentAreaFocus(town)
                } else if selectedPlaceID == nil, let municipality = viewModel.currentVisit?.municipality {
                    requestCurrentAreaFocus(municipality)
                }
            }
        )
    }

    /// ヘッダーが都道府県ページのときだけ、都道府県ごとの塗りの段階を返す(nilなら市区町村のパズル表示)。
    var prefectureConquestLevels: [String: PrefectureConquestLevel]? {
        guard progressPage == .prefectures else { return nil }
        return mapColors.levels
    }

    /// 全ての市区町村を訪れた都道府県。市区町村のパズル表示で県境を金色にする(1.8.0 (27))。
    private var completedPrefectureCodes: Set<String> {
        mapColors.completed
    }

    /// ストアに読み込ませる境界。都道府県ページでは市区町村を描かないので、重い市区町村ファイルを読まない。
    private var loadingBoundaryMode: BoundaryDisplayMode {
        switch progressPage {
        case .municipalities: .municipalities
        case .prefectures: .prefecturesOnly
        }
    }

    /// ヘッダーに出す「東京都千代田区」のような表記。ピン選択中でも、これは常に実際のGPS現在地を指す。
    private var currentLocationName: String? {
        guard let municipality = viewModel.currentVisit?.municipality else { return nil }
        return "\(municipality.prefectureName)\(municipality.municipalityName)"
    }

    /// 地図の左下に出る「マップ」のロゴと法的表示の分の高さ。隠してはいけないので、左下の旅行の操作をこの上に置き、
    /// 右下のボタンも高さをそろえる。
    private static let mapLogoClearance: CGFloat = 28

    /// シート・フッターに隠れる分。詳細表示中は中段まで上がるので地図の半分を空ける。
    /// フッターを出していない間(「日本」の儀式が済むまで)は地図を全面に使う。
    var mapBottomInset: CGFloat {
        guard isFooterVisible else { return 0 }
        // 詳細のシートは中段(画面の半分)で開くので、その上に区域が収まるよう下半分を空ける。
        // 地図の横の欄に出しているときは地図を覆わないので空けない。
        if isShowingDetailRoute, !sheets.usesSidePanel { return camera.mapHeight / 2 }
        return camera.footerHeight + Self.footerBottomPadding
    }

    func mapLayer(prefecture: PrefectureExploration?, summary: ExplorationSummary) -> some View {
        // 長押しした場所の座標を得るためにMapReaderで包む(`handleMapLongPress`)。
        MapReader { proxy in
            // 区域を浮かせている間は地図を動かさない。上へのスワイプで地図までスクロールしてしまうのと、
            // 浮かせた形(浮かせた瞬間の画面の座標で持っている)が下の地図からずれるのを防ぐ。
            Map(
                position: $camera.cameraPosition,
                interactionModes: areaLift.liftedArea == nil ? .all : [],
                selection: $selectedPlaceID
            ) {
                // ピースは地面に敷くものなので、ピンや現在地より先(下)に置く。
                MunicipalityPuzzleLayer(
                    municipalityPieces: puzzleStore.municipalityPieces,
                    municipalityPieceStrokes: puzzleStore.municipalityPieceStrokes,
                    municipalityMeshLines: puzzleStore.municipalityMeshLines,
                    showsMunicipalityMesh: puzzleStore.showsUnvisitedMunicipalities,
                    prefectureBorders: puzzleStore.prefectureBorders,
                    prefectureAreas: puzzleStore.prefectureAreas,
                    visitedCodes: visitedMunicipalityCodes,
                    designatedCityOutlines: puzzleStore.designatedCityOutlines,
                    designatedCities: mapColors.cities,
                    designatedCityWardCodes: puzzleStore.designatedCityWardCodes,
                    frameLines: puzzleStore.frameLines,
                    completedPrefectureCodes: completedPrefectureCodes,
                    currentCode: viewModel.currentVisit?.municipality.code,
                    prefectureConquestLevels: prefectureConquestLevels,
                    emphasis: areaEffect.emphasis,
                    // 線の太さはカメラが止まったときだけ、ピースの入れ替えと同じ更新で変わる(`MunicipalityPuzzleStore.lineWidths`)。
                    lineWidths: puzzleStore.lineWidths
                )
                UserAnnotation()
                if showsPlacePins {
                    VisitMarkers(
                        places: savedPlaces, selection: selectedPlaceID,
                        store: silhouetteStore, stampRegion: stampRegion,
                        collapsedCities: progressPage == .municipalities && puzzleStore.showsUnvisitedMunicipalities ? [] : mapColors.cities.visitedKeys
                    )
                }
                // 再記録した場所の上に吹き出しを重ねる。
                // 選択用のtagを付けないので、地図の選択(selectedPlaceID)には関わらない。
                // 記録した直後の手応えなので、ピンを隠していても出す。
                if let confirmation = ceremony.rerecordConfirmation, confirmation.stage != .updated,
                   let place = savedPlaces.first(where: { $0.persistentModelID == confirmation.placeID }) {
                    Annotation(coordinate: place.coordinate, anchor: .bottom) {
                        MapRerecordCallout(
                            placeName: confirmation.placeName,
                            isDismissing: confirmation.stage == .dismissing
                        )
                    } label: {
                        EmptyView()
                    }
                    .annotationTitles(.hidden)
                }
                // 地図を長押しした区域の名前。市区町村名を常に描くとAppleマップ標準の地名と二重に見えるため、
                // 知りたい所を長押ししたときだけ出す(`PressedAreaName`)。ピンより後(上)に置き、ピンに隠れないようにする。
                // 押している間は浮かせた区域と一緒に`MapLiftedAreaOverlay`が出し、ここは指を離した後だけ出す。
                if let pressedAreaName {
                    Annotation(coordinate: pressedAreaName.coordinate, anchor: .bottom) {
                        MapAreaNameCallout(name: pressedAreaName.name, isVisited: isAreaVisited(pressedAreaName.code))
                    } label: {
                        EmptyView()
                    }
                    .annotationTitles(.hidden)
                }
            }
            // タップはピンの選択に使うので、区域名は長押しで出す(`onTapGesture`だとピンを選べなくなる。`MapLongPressGesture`参照)。
            .gesture(MapLongPressGesture { event in
                handleMapLongPress(event, proxy: proxy)
            })
            // 浮かせた区域は地図と同じ大きさで重ねる(形を地図のビューの座標で持っているため)。
            .overlay {
                MapLiftedAreaOverlay(controller: areaLift)
            }
            // 長押しが効いたと指で分かるよう、区域を浮かせるたびに軽く震わせる。
            .sensoryFeedback(.impact(weight: .light), trigger: areaLift.liftedArea?.area) { _, newValue in newValue != nil }
            .mapStyle(MapAppearance.mapStyle)
            .mapControls {
                MapCompass()
                MapScaleView()
            }
            // 動かしている最中に市区町村ポリゴンを読み込み直すと重くなるため、カメラが止まった時だけ表示範囲を伝える。
            .onMapCameraChange(frequency: .onEnd) { context in
                handleCameraSettled(at: context.region.center)
                camera.visibleMapRect = context.rect
                MapRegionMemory.save(context.region)
                // ヘッダー・シートの裏にも地図は映っているので、ビュー全体を基準に読み込む(`MapFullFrameRect`参照)。
                let fullFrameRect = MapFullFrameRect.rect(
                    visibleRect: context.rect, mapHeight: camera.mapHeight, topInset: camera.headerOverlayHeight, bottomInset: mapBottomInset
                )
                let scale = BoundaryMapScale(visibleRect: context.rect, mapWidthPoints: camera.mapWidth)
                // 区域へ寄せる移動がすぐ始まるなら、その移動が止まってから読み込む(`MapAreaFocusGate`)。
                if !camera.areaFocusGate.deferIfPreparing(MKCoordinateRegion(fullFrameRect), scale: scale) {
                    puzzleStore.showRegion(MKCoordinateRegion(fullFrameRect), scale: scale)
                }
                areaEffect.cameraDidSettle(visibleRect: context.rect)
                if let scale {
                    switchToMunicipalityPageIfZoomedIn(scale: scale)
                }
            }
            // 地図を動かしている間は脈打ちを止める。操作中は毎フレーム呼ばれるため、ここでは脈打ち中かを見るだけにし、
            // 止めるときの1回しか状態を書き換えない(書き換えるたびに画面全体が描き直されるため)。
            .onMapCameraChange(frequency: .continuous) { _ in
                if areaEffect.isPulsing {
                    areaEffect.stopPulse()
                }
            }
            .onChange(of: loadingBoundaryMode, initial: true) { _, mode in
                puzzleStore.setDisplayMode(mode)
            }
            .onGeometryChange(for: CGFloat.self) { proxy in
                proxy.size.width
            } action: { width in
                camera.mapWidth = width
                areaEffect.updateMapWidth(width)
            }
            // シートに隠れる分をセーフエリアから除き、法的表示とカメラの中心をシートの上に収める。
            .safeAreaPadding(.bottom, mapBottomInset)
            // MapKit標準のコンパス/スケールはセーフエリアを避けて自動配置されるため、
            // ヘッダーの実測高さ分だけ上のセーフエリアも広げて、両者が重ならないようにする。
            .safeAreaPadding(.top, camera.headerOverlayHeight)
            .overlay(alignment: .top) {
                // safeAreaInsetだとカメラの表示枠まで縮むため、overlayで地図の上に重ねるだけにする。
                VStack(alignment: .trailing, spacing: 4) {
                    MapProgressHeader(
                        prefecture: prefecture,
                        summary: summary,
                        prefectureMap: prefecture.flatMap { silhouetteStore.prefectureMaps[$0.code] },
                        japanMap: silhouetteStore.japanMap,
                        page: progressPageBinding,
                        showPrefecture: showPrefectureProgress,
                        showNationwide: showNationwideProgress
                    )
                        .frame(maxWidth: .infinity, alignment: .leading)
                    if let travel = mapTravel, let place = travel.place {
                        // 地図の高さ計測で、非表示の旅行標識の状態までSwiftUIがコピーしないようにする。
                        AnyView(MapTripBadge(place: place, travel: travel, open: { openTripTown($0) })
                            .id(travel.activityID)
                            .frame(maxWidth: .infinity, alignment: .center))
                    } else if let currentLocationName {
                        MapCurrentLocationBadge(
                            name: currentLocationName, isRecorded: isCurrentPlaceVisited, onTap: handleCurrentLocationBadgeTap
                        )
                        .frame(maxWidth: .infinity, alignment: .center)
                    }
                }
                .padding(.horizontal, 16)
                .padding(.top, 2)
                .padding(.bottom, 8)
                .onGeometryChange(for: CGFloat.self) { proxy in
                    proxy.size.height
                } action: { height in
                    camera.headerOverlayHeight = height
                }
            }
            .overlay(alignment: .bottomLeading) {
                if let travel = mapTravel, isFooterVisible, !sheets.isSheetExpanded,
                   badgeAnnouncement == nil, !isShowingDetailRoute || sheets.usesSidePanel,
                   viewModel.locationIssue == nil || travel.place != nil {
                    MapTripControl(
                        travel: travel,
                        isGuiding: sheets.isTripGuidePending && !ceremony.isPresentingVisit && !sheets.isSettingsPresented,
                        finishGuide: { sheets.isTripGuidePending = false }
                    )
                        .padding(.leading, 16)
                        .padding(.trailing, 88)
                        .padding(.bottom, mapBottomInset + Self.mapLogoClearance + 4)
                }
            }
            .overlay(alignment: .bottomTrailing) {
                VStack(spacing: 12) {
                    Button("現在地へ戻る", systemImage: "location.fill") {
                        selectedPlaceID = nil
                        refreshLocation()
                    }
                    .labelStyle(.iconOnly)
                    .font(.title2)
                    .frame(width: 56, height: 56)
                    .contentShape(Circle())
                    .glassEffect(.regular, in: Circle())
                    .disabled(viewModel.isBusy)

                    MapPinVisibilityButton(showsPins: $showsPlacePins)
                }
                .padding(.trailing, 16)
                .padding(.bottom, mapBottomInset + Self.mapLogoClearance)
            }
        }
    }
}
