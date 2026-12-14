import MapKit
import Observation
import os

/// 地図に載せる境界のピース1枚(島1つぶん)。`MKPolygon`は穴(飛び地)を表現するために使う。
struct BoundaryPiece: Identifiable {
    /// LOD・レイヤ・コード・島の番号の組み合わせ。同じ市区町村でも島ごと・LODごとに別のピースになる。
    let id: String
    /// 市区町村のピースなら行政区域コード、県境のピースなら都道府県コード。
    let code: String
    let polygon: MKPolygon
    /// 穴のあるピースの輪郭(外周と各穴)を、それぞれ穴の無いポリゴンにしたもの。穴が無ければnilで、線は`polygon`の縁取りで描く。
    ///
    /// MapKitは穴のあるポリゴンの縁取りを、同じ太さを指定しても穴の無いポリゴンより太くぼやけて描く
    /// (iOS 26.5シミュレータで確認。川越市・小金井市など飛び地を囲む市区町村や、東京都などの境界だけが、
    /// 地図を引いたときに県境のような太い線に見えていた。穴を外すと他と同じ太さになる)。
    /// そのため穴のあるピースは、塗りだけを`polygon`で描き、線はこの輪郭で別に描く(`MunicipalityPuzzleLayer`)。
    /// `MKPolyline`ではなくポリゴンにしているのは、縁取りと同じ階層(`mapOverlayLevel`)に置けるようにするため
    /// (線は`.aboveLabels`に置くと描かれず、既定の階層では灰色の県境の下に隠れることがある)。
    let outlines: [BoundaryOutline]?
    /// 元の境界(`AdministrativeBoundary.polygons`)での島の番号。線の区切り(`MunicipalityPuzzleStore.municipalityPieceStrokes`)を
    /// 元の形から作るのに使う。テストなどで元の形が無ければnil。
    let polygonIndex: Int?

    init(id: String, code: String, shape: BoundaryPolygon, polygonIndex: Int? = nil) {
        self.id = id
        self.code = code
        self.polygonIndex = polygonIndex
        let holes = shape.holes.map { MKPolygon(coordinates: $0, count: $0.count) }
        polygon = MKPolygon(coordinates: shape.exterior, count: shape.exterior.count, interiorPolygons: holes)
        if shape.holes.isEmpty {
            outlines = nil
        } else {
            let rings = [shape.exterior] + shape.holes
            outlines = rings.enumerated().map { index, ring in
                BoundaryOutline(id: "\(id)/outline/\(index)", polygon: MKPolygon(coordinates: ring, count: ring.count))
            }
        }
    }
}

/// 穴のあるピースの輪郭1つ(外周または穴1つ)。縁取りを描くためだけに使い、塗らない。
struct BoundaryOutline: Identifiable {
    /// ピースのidと輪の番号(0が外周、1以降が穴)の組み合わせ。
    let id: String
    /// 穴を持たないポリゴン。
    let polygon: MKPolygon
}

/// 地図に載せる網目の線1本。
struct BoundaryLinePiece: Identifiable {
    /// LODと線のid(ファイルidとファイル内の番号)の組み合わせ。
    let id: String
    let polyline: MKPolyline
}

/// 地図に載せる県境・海岸線1本を、線をなぞって往復する面積0のポリゴンにしたもの(1.8.0 (24))。縁取りだけで描く。
///
/// `MKPolyline`ではなくポリゴンにしているのは、市・23区の外周や現在地の縁取り(どれもポリゴン)と書いた順で重ねるため。
/// 線(`MapPolyline`)は`.aboveLabels`に置くと描かれず、既定の階層では同じ階層のポリゴンの縁取りより下に描かれ、
/// 県境と重なる辺で市・23区の外周の色が県境の上に出ていた(iOS 26.5シミュレータで確認)。
/// 往復の辺は同じ1本の縁取りの中なので、半透明でも濃く重ならない(県境の色は不透明)。
///
/// 1.8.0 (27)からは、県境に加えて23区・政令指定都市の外周と、県境や外周に面する市区町村の線もこの形で描く。
/// 優先の高い線と重なる辺を抜いた区間(`BoundaryFrameNetwork`)は、輪ではなく途切れた線になるため。
struct BoundaryStrokePiece: Identifiable {
    /// LODと線のid(ファイルidとファイル内の番号)と区間の組み合わせ。
    let id: String
    let polygon: MKPolygon
    /// この区間の持ち主(`BoundaryChain.label`)。県境なら面する都道府県のコード、外周や市区町村の線なら
    /// その辺を外周に持つ23区・政令指定都市のキー。描く側が色や描くかどうかを決めるのに使う。
    let owners: Set<String>

    /// 線の頂点を行きと帰りで並べた座標(始点 → 終点 → 始点の1つ手前まで)。閉じる辺が始点に戻るだけになり、余計な辺が出ない。
    static func tracingCoordinates(of line: [CLLocationCoordinate2D]) -> [CLLocationCoordinate2D] {
        guard line.count > 2 else { return line }
        return line + line.dropFirst().dropLast().reversed()
    }
}

/// 23区・政令指定都市の外周の一区間(1.8.0 (27))。枠を描くとき(区を訪れた市)は枠の色の`stroke`で、
/// 描かないときは網目と同じ見た目の`polyline`で描く。網目からはこの区間を抜いてあるため(`BoundaryFrameNetwork`)。
struct BoundaryFrameLine: Identifiable {
    let stroke: BoundaryStrokePiece
    /// 網目の線(`MapPolyline`)と同じ描き方にするための線。網目は線で描いており、訪れた区の縁取り(ポリゴン)より
    /// 必ず下に描かれる。代わりを務めるこの区間も同じ線にして、その上下関係を保つ。
    let polyline: MKPolyline

    var id: String { stroke.id }
    var owners: Set<String> { stroke.owners }
    /// 県境・海岸線にも乗る23区の外周の区間か(1.8.0 (30))。23区の外周を描くときだけ描き、描かないときは県境に任せる。
    var isOnPrefectureLine: Bool { owners.contains(BoundaryFrameNetwork.prefectureLineLabel) }
}

/// 地図の表示範囲と表示モードに合わせて、描くべき市区町村のピースと県境を用意する。
///
/// 流れ: 表示範囲 → LOD決定(ヒステリシス付き) → 範囲に重なるファイルを読み込み → 範囲内・十分な大きさのピースだけを残す。
/// 訪問済みかどうかはここでは持たない(SwiftDataの記録が唯一の正)。塗り分けは`MunicipalityPuzzleLayer`が行う。
@Observable
final class MunicipalityPuzzleStore {
    /// 今の表示範囲で描ける市区町村のピース。県境のみの表示モードでは空。
    private(set) var municipalityPieces: [BoundaryPiece] = []
    /// 今の表示範囲の県境と海岸線。1本の県境は1回だけ入っている。面する都道府県が変わるところで区切ってある
    /// (`owners`が面する都道府県。完全制覇した県の県境だけ色を変えるため、1.8.0 (27))。
    /// 23区の外周に乗る区間は別に区切り、`owners`に`TokyoSpecialWards.key`も入れてある(1.8.0 (30))。
    private(set) var prefectureBorders: [BoundaryStrokePiece] = []
    /// 未訪問の市区町村の網目を描く線(県内の市区町村どうしの境)。網目を描く縮尺の市区町村モードのときだけ用意する(それ以外は空)。
    ///
    /// 以前は未訪問の市区町村を1つずつ透明のポリゴン(縁取りだけ)で描いており、網目が出る縮尺では1画面に
    /// 500〜600枚が載って重かった。MapKitは1枚ごとに描画を持つため、境を県ごとの一筆書きの線(数本)にまとめて枚数を減らしている。
    /// 隣り合う境を両側から2回描くことも無くなる。
    /// 23区・政令指定都市の外周に乗る区間は抜いてあり、`frameLines`が引き受ける(1.8.0 (27))。
    private(set) var municipalityMeshLines: [BoundaryLinePiece] = []
    /// 今の表示範囲の都道府県の面。制覇率の塗り専用で、「県境のみ」の読み込みのときだけ用意する(それ以外は空)。
    private(set) var prefectureAreas: [BoundaryPiece] = []
    /// 今の表示範囲の政令指定都市の外周(`DesignatedCityOutline`)。`code`は`DesignatedCity.key`。
    /// 中の薄い塗り専用で穴を持たない(線は`frameLines`)。市区町村の読み込みのときだけ用意する(それ以外は空)。
    private(set) var designatedCityOutlines: [BoundaryPiece] = []
    /// 今の表示範囲の東京23区(1.8.0 (22))と政令指定都市の外周の線。県境・海岸線と重なる辺を抜いて区切ってある
    /// (`BoundaryFrameNetwork.frameChains`、1.8.0 (27))。`owners`は`TokyoSpecialWards.key`か`DesignatedCity.key`
    /// (隣り合う2つの市の境は両方)。市区町村の読み込みのときだけ用意する(それ以外は空)。
    /// 23区だけは県境・海岸線に乗る区間も入っている(`BoundaryFrameLine.isOnPrefectureLine`、1.8.0 (30))。
    private(set) var frameLines: [BoundaryFrameLine] = []
    /// 県境・海岸線か23区・政令指定都市の外周に面する市区町村のピースの線(キーはピースのid)。
    /// 県境・海岸線と重なる辺を抜き、外周に乗る辺は`owners`で分けてある(1.8.0 (27))。
    /// ここに無いピースは、どの辺も優先の高い線と重ならないので、ピースの縁取りでそのまま描く。
    private(set) var municipalityPieceStrokes: [String: [BoundaryStrokePiece]] = [:]
    /// 未訪問の市区町村(網目)まで描くか。falseのときは訪問済み・現在地のピースだけを描く。
    private(set) var showsUnvisitedMunicipalities = false
    /// 読み込んだ市区町村のうち、政令指定都市の区のコード。網目を描かない縮尺では区のピースを描かず、
    /// 市の外周と塗りだけで示すのに使う(`MunicipalityPuzzleLayer.visibleMunicipalityPieces`)。
    private(set) var designatedCityWardCodes: Set<String> = []
    private(set) var displayMode: BoundaryDisplayMode = .municipalities
    /// 今の縮尺での線の太さ。ピースと同じ更新で書き換える(下の`load`参照)。
    private(set) var lineWidths = BoundaryLineWidths.widest

    // 描画範囲で省かれる飛び地も含めた、カメラ用の区域全体の範囲。
    @ObservationIgnored private var municipalityFocusBounds: [String: MKMapRect] = [:]
    // 都道府県の面は「県境のみ」の表示で、しかも表示範囲の分しか読み込まれないため、カメラ用に県全体の島を別に持つ。
    // 現在地のある島を選ぶ必要があるので、市区町村と違い外接矩形ではなく島の形のまま持つ。
    @ObservationIgnored private var prefectureFocusIslands: [String: [MKPolygon]] = [:]
    @ObservationIgnored private let repository: BoundaryRepository
    @ObservationIgnored private var manifest: BoundaryManifest?
    @ObservationIgnored private var currentLOD: Int?
    /// 表示モードだけが変わったときに、同じ範囲で読み込み直すために覚えておく。
    @ObservationIgnored private var lastRegion: MKCoordinateRegion?
    /// 最後にカメラが止まったときの縮尺。線の太さを決めるのに使う。レイアウト前(地図の横幅が0)はnil。
    @ObservationIgnored private var lastScale: BoundaryMapScale?
    @ObservationIgnored private var loadTask: Task<Void, Never>?
    /// 表示中の図形と少量の画面外の図形だけを残す。近距離の往復では同じMapKitオブジェクトを使う。
    static let offscreenAllowance = 64
    @ObservationIgnored private var requested: LoadRequest?

    private struct LoadRequest: Equatable {
        let box: GeoBoundingBox
        let mode: BoundaryDisplayMode
        let scale: BoundaryMapScale?
    }

    @ObservationIgnored private var pieceCache: [String: BoundaryPiece] = [:]
    @ObservationIgnored private var polylineCache: [String: MKPolyline] = [:]
    @ObservationIgnored private var strokePolygonCache: [String: MKPolygon] = [:]
    /// 区をつなぎ合わせた市の外周。LODが変わるまで使い回す(キーは`DesignatedCity.key`)。
    @ObservationIgnored private var designatedCityCache: [String: AdministrativeBoundary] = [:]
    /// 辺の持ち主の表と、作ったときに読み込んでいたファイルの組み合わせ。同じ組み合わせなら作り直さない。
    @ObservationIgnored private var frameNetwork: (key: String, network: BoundaryFrameNetwork)?
    /// 市区町村のピースの線の区切り(キーはピースのid、nilは区切らない)。辺の持ち主の表を作り直したら捨てる
    /// (隣の県の県境線を読み込んだかどうかで区切りが変わるため)。区間の形(`strokePolygonCache`)はidが同じなら使い回す。
    @ObservationIgnored private var pieceChainCache: [String: [BoundaryRingChain]?] = [:]
    /// 長押しした場所の区域名を調べるための、読み込み済みの区域の形(市区町村モードなら市区町村、県境のみなら都道府県)。
    /// 描画には使わないので観測しない(書き換えても地図の再評価が走らないように)。
    @ObservationIgnored private var tappableLOD: Int?
    @ObservationIgnored private var tappableAreas: [AdministrativeBoundary] = []
    /// 市区町村モードで引いているとき、長押しで都道府県から浮かせるための都道府県の形(`AreaPressLevels`、1.8.0 (31))。
    /// 市区町村モードでは都道府県の面を読み込まないので、県から始める縮尺のときだけ別に読む(それ以外は空)。
    @ObservationIgnored private var pressablePrefectures: [AdministrativeBoundary] = []
    @ObservationIgnored private let logger = Logger(subsystem: "com.wakasugi.yorimichi", category: "MunicipalityPuzzle")

    /// 画面の少し外側まで先に用意しておき、ドラッグ中に端が欠けて見えるのを減らす(上下左右それぞれ表示範囲の20%)。
    /// 表示範囲は、ヘッダー・シートの裏も含めた地図のビュー全体(`MapFullFrameRect`)を渡してもらう前提。
    /// 用意する面積は50%で表示範囲の4倍、20%で約2倍になり、描くピースもほぼ面積に比例して増えるため小さめにしている。
    private static let prefetchMarginRatio = 0.2

    /// これより広い範囲(日本が画面の一部にしか映らない縮尺)では境界を描かない。
    /// 線が日本列島を覆って黒い塊に見えるだけで、情報にならないため。全国表示(約2,000km)は含む。
    private static let maximumVisibleWidthMeters = 4_000_000.0

    init(repository: BoundaryRepository = .bundled()) {
        self.repository = repository
    }

    /// 画面外の飛び地も含め、現在地の市区町村全体の範囲を事前に用意する。
    func prepareFocusRect(forMunicipality code: String, prefectureCode: String) async {
        guard municipalityFocusBounds[code] == nil else { return }
        do {
            let manifest = try await repository.loadManifest()
            guard let lod = manifest.lods.map(\.id).max() else { return }
            // 最詳細LODの標準フィルターは0。表示用と同じ条件でキャッシュを共有する。
            let selector = BoundaryLODSelector(transitions: manifest.lodTransitions)
            let boundaries = try await repository.boundaries(
                in: manifest.files(in: .municipalities, lod: lod, prefectureCode: prefectureCode),
                pieceFilter: BoundaryPieceFilter(visibleWidthMeters: selector.minimumVisibleWidthMeters(of: lod))
            )
            try Task.checkCancellation()
            guard let boundary = boundaries.first(where: { $0.code == code }) else { return }
            let polygons = boundary.polygons.map { polygon in
                MKPolygon(coordinates: polygon.exterior, count: polygon.exterior.count)
            }
            municipalityFocusBounds[code] = boundingRect(of: polygons)
        } catch is CancellationError {
            return
        } catch {
            logger.error("市区町村全体の表示範囲を読み込めませんでした: \(String(describing: error), privacy: .public)")
        }
    }

    /// 表示モードや表示範囲によらず、都道府県全体へ寄せられるように県の島を事前に用意する。
    /// カメラの範囲を決めるだけなので、最も粗いLOD(1県あたり数KB)で足りる。
    func prepareFocusRect(forPrefecture code: String) async {
        guard prefectureFocusIslands[code] == nil else { return }
        do {
            let manifest = try await repository.loadManifest()
            // LOD0は全国1ファイルで都道府県コードを持たないため、県単位のファイルがある最も粗いLODを使う。
            let lod = manifest.lods.map(\.id).sorted().first { lod in
                !manifest.files(in: .prefectures, lod: lod, prefectureCode: code).isEmpty
            }
            guard let lod else { return }
            // リポジトリはファイル単位でキャッシュするため、表示用の読み込みと同じフィルターにそろえる
            // (違う条件で先に読むと、表示側がその条件の結果を使い回してしまう)。
            let selector = BoundaryLODSelector(transitions: manifest.lodTransitions)
            let boundaries = try await repository.boundaries(
                in: manifest.files(in: .prefectures, lod: lod, prefectureCode: code),
                pieceFilter: BoundaryPieceFilter(visibleWidthMeters: selector.minimumVisibleWidthMeters(of: lod))
            )
            try Task.checkCancellation()
            guard let boundary = boundaries.first(where: { $0.code == code }) else { return }
            prefectureFocusIslands[code] = boundary.polygons.map { polygon in
                MKPolygon(coordinates: polygon.exterior, count: polygon.exterior.count)
            }
        } catch is CancellationError {
            return
        } catch {
            logger.error("都道府県全体の表示範囲を読み込めませんでした: \(String(describing: error), privacy: .public)")
        }
    }

    /// 地図のカメラが止まるたびに呼ぶ。前回の読み込みが終わっていなければ取り消して、最新の範囲だけを反映する。
    /// - Parameter scale: 画面に見えている範囲の縮尺。線の太さを決める。nilなら太さは変えない。
    func showRegion(_ region: MKCoordinateRegion, scale: BoundaryMapScale?) {
        lastRegion = region
        if let scale {
            lastScale = scale
        }
        reload()
    }

    func setDisplayMode(_ mode: BoundaryDisplayMode) {
        guard mode != displayMode else { return }
        displayMode = mode
        reload()
    }

    // MARK: - 読み込み済みの形の問い合わせ
    //
    // 市区町村のフォーカスは事前に用意した全域の範囲を優先する。
    // それ以外は描画用のピースを参照するため、画面外や小さい島は含まれない。

    /// 地図を長押しした場所の区域。市区町村モードなら市区町村、県境のみのモードなら都道府県を返す。
    /// 名前の吹き出しと、区域を浮かせて描く形(`LiftedArea`)に使う。
    /// 読み込み済みの範囲(表示範囲の少し外まで)だけを調べる。区域の外(海など)や、小さすぎて読み込んでいない島ならnil。
    func area(at coordinate: CLLocationCoordinate2D) -> AdministrativeBoundary? {
        AreaHitTest.boundary(containing: coordinate, in: tappableAreas)
    }

    /// 政令指定都市の区から、その市まるごとの形(区をつなぎ合わせた外周。`code`は`DesignatedCity.key`)。
    /// 東京23区の区なら23区まるごとの形(`code`は`TokyoSpecialWards.key`、1.8.0 (29))。
    /// 区でなければ(または区が読み込まれていなければ)nil。区は都道府県単位で読み込まれるので、市の区はそろっている。
    func designatedCity(ofWard ward: AdministrativeBoundary) -> AdministrativeBoundary? {
        // 新しい縮尺の境界を構築中は、まだ画面にある旧縮尺の外周を新しいキャッシュに混ぜない。
        let canCache = tappableLOD == currentLOD
        if TokyoSpecialWards.contains(code: ward.code) {
            return tokyoSpecialWards(from: tappableAreas, canCache: canCache).first
        }
        return designatedCities(from: wards(inSameCityAs: ward), canCache: canCache).first
    }

    /// 政令指定都市の区(東京23区の区)と同じ市(23区)の、読み込み済みの区すべて。区でなければ空。
    /// 市まるごとから区へ切り替える演出で、市の中の区の境を描くのに使う(1.8.0 (30))。
    func wards(inSameCityAs ward: AdministrativeBoundary) -> [AdministrativeBoundary] {
        if TokyoSpecialWards.contains(code: ward.code) {
            return tappableAreas.filter { TokyoSpecialWards.contains(code: $0.code) }
        }
        guard let cityName = DesignatedCity.cityName(ofWard: ward.name) else { return [] }
        return tappableAreas.filter {
            $0.prefectureCode == ward.prefectureCode && DesignatedCity.cityName(ofWard: $0.name) == cityName
        }
    }

    /// 長押しで浮かせる都道府県の形(1.8.0 (31))。市区町村モードで県から始める縮尺(`AreaPressLevels`)のときだけ読み込んである。
    /// 読み込んでいなければnil(そのときは県を飛ばして、市・市区町村から浮かせる)。
    func prefecture(code: String) -> AdministrativeBoundary? {
        pressablePrefectures.first { $0.code == code }
    }

    /// 都道府県の、読み込み済みの市区町村すべて。県から一段降りる演出で、県の中の市区町村の境を描くのに使う(1.8.0 (31))。
    func municipalities(inPrefecture code: String) -> [AdministrativeBoundary] {
        guard displayMode == .municipalities else { return [] }
        return tappableAreas.filter { $0.prefectureCode == code }
    }

    /// 市区町村へ地図を寄せる範囲(`BoundaryFocusRect`参照)。記録時と現在地ボタンで使う。
    func focusRect(forMunicipality code: String, containing coordinate: CLLocationCoordinate2D) -> MKMapRect? {
        guard let bounds = municipalityFocusBounds[code] ?? boundingRect(forMunicipality: code) else { return nil }
        // 広い市町村や離島・飛び地も切り取らず、区域全体を収める。
        return BoundaryFocusRect.rect(enclosing: bounds, including: coordinate, maximumSideMeters: nil)
    }

    /// 現在地と関係なく、市区町村そのものへ地図を寄せる範囲。バッジの詳細から未訪問の街を見せるときに使う。
    /// 先に`prepareFocusRect(forMunicipality:prefectureCode:)`で全域の範囲を用意すること。
    func focusRect(forMunicipality code: String) -> MKMapRect? {
        guard let bounds = municipalityFocusBounds[code] ?? boundingRect(forMunicipality: code) else { return nil }
        let center = MKMapPoint(x: bounds.midX, y: bounds.midY).coordinate
        return BoundaryFocusRect.rect(enclosing: bounds, including: center, maximumSideMeters: nil)
    }

    /// 都道府県の制覇率の表示で、その都道府県へ地図を寄せる範囲。記録時・現在地ボタン・ピン選択・表示切り替えで使う。
    /// 県全体を収めたいので、市区町村用の長さの上限(100km)は適用しない。
    func focusRect(forPrefecture code: String, containing coordinate: CLLocationCoordinate2D) -> MKMapRect? {
        let islands = prefectureFocusIslands[code] ?? polygons(in: prefectureAreas, code: code)
        return BoundaryFocusRect.rect(islands: islands, containing: coordinate, maximumSideMeters: nil)
    }

    /// 市区町村の読み込み済みのピースすべてを囲む範囲。
    func boundingRect(forMunicipality code: String) -> MKMapRect? {
        boundingRect(of: polygons(in: municipalityPieces, code: code))
    }

    /// 都道府県の読み込み済みの面すべてを囲む範囲。
    func boundingRect(forPrefecture code: String) -> MKMapRect? {
        boundingRect(of: polygons(in: prefectureAreas, code: code))
    }

    private func polygons(in pieces: [BoundaryPiece], code: String) -> [MKPolygon] {
        pieces.filter { $0.code == code }.map(\.polygon)
    }

    private func boundingRect(of polygons: [MKPolygon]) -> MKMapRect? {
        guard let first = polygons.first else { return nil }
        return polygons.dropFirst().reduce(first.boundingMapRect) { $0.union($1.boundingMapRect) }
    }

    private func reload() {
        guard let region = lastRegion else { return }
        let mode = displayMode
        let scale = lastScale
        let request = LoadRequest(box: region.boundingBox, mode: mode, scale: scale)
        // 同一のカメラ停止通知は読み込み中でも共有する。失敗した時だけ再試行を許可する。
        guard requested != request else { return }
        requested = request
        loadTask?.cancel()
        loadTask = Task {
            guard !Task.isCancelled else { return }
            await load(region: region, mode: mode, scale: scale)
        }
    }

    /// 読み込みが終わってから、ピース・線・太さをまとめて書き換える。
    ///
    /// 間に`await`を挟まずに書き換えるので、地図の再評価は1回で済む。線の太さを地図側で先に変えると、
    /// 古いピースを新しい太さで描き直した直後に、読み込みを終えたピースの入れ替えでもう一度描き直すことになるため、
    /// 太さもここで一緒に書き換える。
    private func load(region: MKCoordinateRegion, mode: BoundaryDisplayMode, scale: BoundaryMapScale?) async {
        let visibleWidth = region.widthMeters
        guard visibleWidth <= Self.maximumVisibleWidthMeters else {
            prefectureBorders = []
            prefectureAreas = []
            municipalityPieces = []
            municipalityMeshLines = []
            designatedCityOutlines = []
            frameLines = []
            municipalityPieceStrokes = [:]
            tappableAreas = []
            pressablePrefectures = []
            if !designatedCityWardCodes.isEmpty {
                designatedCityWardCodes = []
            }
            discardGeometry()
            updateLineWidths(for: scale)
            try? await repository.retainVisibleOverview([]) // 失敗は新しい範囲への切り替えによるキャンセルのみ。
            return
        }
        do {
            let manifest = try await loadManifestIfNeeded()
            let selector = BoundaryLODSelector(transitions: manifest.lodTransitions)
            let lod = selector.lod(current: currentLOD ?? selector.coarsestLOD, visibleWidthMeters: visibleWidth)
            let searchBox = region.expanded(by: Self.prefetchMarginRatio).boundingBox
            // 読み込み時は「このLODで最も拡大した状態」でも見えない島だけを捨てる。キャッシュを縮尺に依存させないため。
            let loadFilter = BoundaryPieceFilter(visibleWidthMeters: selector.minimumVisibleWidthMeters(of: lod))

            let borderFiles = manifest.files(in: .prefectureLines, lod: lod, intersecting: searchBox)
            let areaLayer: BoundaryLayer = mode == .municipalities ? .municipalities : .prefectures
            let areaFiles = manifest.files(in: areaLayer, lod: lod, intersecting: searchBox)
            let needsPressable = mode == .municipalities &&
                visibleWidth >= AreaPressLevels.prefectureFirstMinimumWidthMeters * Self.pressablePrefectureLoadRatio
            let pressFiles = needsPressable ? manifest.files(in: .prefectures, lod: lod, intersecting: searchBox) : []
            try await repository.retainVisibleOverview(lod == 1 ? borderFiles + areaFiles + pressFiles : [])
            let borderLines = try await repository.lines(in: borderFiles, pieceFilter: loadFilter)
            // 広域では網目が細かすぎて見分けられず重いだけなので、県境と訪問済みの市区町村だけを描く。
            let showsUnvisited = UnvisitedMunicipalityVisibility.isVisible(
                current: showsUnvisitedMunicipalities, visibleWidthMeters: visibleWidth
            )
            // 網目の線は省かない。つながった境を一筆書きにした線は閉じていることがあり、海岸線と同じ規則
            // (閉じた小さい線を省く)を当てると、ほかの市区町村に囲まれた小さな町の輪郭が消えてしまう。
            // 以前のポリゴンでも各市区町村の最大のピースは必ず描いていたので、それに合わせる。
            // 小さすぎて描けない島の中の境は、データ生成時にLODごとに捨ててある。
            var meshLines: [BoundaryLine] = []
            if mode == .municipalities, showsUnvisited {
                meshLines = try await repository.lines(
                    in: manifest.files(in: .municipalityLines, lod: lod, intersecting: searchBox),
                    pieceFilter: Self.keepsEveryLine
                )
            }
            // 県境のみのモードでは、重い市区町村ファイルはそもそも読まない。
            // 代わりに都道府県の面を読む(都道府県の制覇率を塗る表示で使う。47件なので軽い)。
            var municipalities: [AdministrativeBoundary] = []
            var prefectures: [AdministrativeBoundary] = []
            switch mode {
            case .municipalities:
                municipalities = try await repository.boundaries(in: areaFiles, pieceFilter: loadFilter)
            case .prefecturesOnly:
                prefectures = try await repository.boundaries(in: areaFiles, pieceFilter: loadFilter)
            }
            // 県から浮かせる縮尺に近づいたら、浮かせる県の形も用意しておく(長押しの瞬間に待たずに浮かせるため)。
            // 1県あたり数十KB程度で、リポジトリがファイルごとにキャッシュするので、行き来しても読み直さない。
            let pressable = try await repository.boundaries(in: pressFiles, pieceFilter: loadFilter)
            try Task.checkCancellation()

            if lod != currentLOD {
                discardGeometry()
                currentLOD = lod
            }
            let cities = designatedCities(from: municipalities)
            let frames = tokyoSpecialWards(from: municipalities) + cities
            let network = try await frameNetwork(
                key: "lod\(lod)/" + (borderFiles + areaFiles).map(\.id).sorted().joined(separator: ","),
                prefectureLines: borderLines, areas: mode == .municipalities ? municipalities : prefectures, frames: frames
            )
            let drawFilter = BoundaryPieceFilter(visibleWidthMeters: visibleWidth)
            prefectureBorders = makePrefectureBorderPieces(
                lod: lod, from: borderLines, network: network, within: searchBox, filter: drawFilter
            )
            municipalityMeshLines = makeMeshPieces(lod: lod, from: meshLines, network: network, within: searchBox)
            prefectureAreas = makePieces(.prefectures, lod: lod, from: prefectures, within: searchBox, filter: drawFilter)
            let pieces = makePieces(.municipalities, lod: lod, from: municipalities, within: searchBox, filter: drawFilter)
            municipalityPieces = pieces
            municipalityPieceStrokes = makePieceStrokes(for: pieces, from: municipalities, network: network)
            designatedCityOutlines = makePieces("designatedCity", lod: lod, from: cities, within: searchBox, filter: drawFilter)
            frameLines = makeFrameLines(lod: lod, from: frames, network: network, within: searchBox, filter: drawFilter)
            trimGeometry()
            tappableLOD = lod
            tappableAreas = mode == .municipalities ? municipalities : prefectures
            pressablePrefectures = mode == .municipalities ? pressable : prefectures
            // 同じ値を書き戻しても観測している地図全体の再評価が走るため、変わったときだけ書き換える。
            if showsUnvisited != showsUnvisitedMunicipalities {
                showsUnvisitedMunicipalities = showsUnvisited
            }
            let wardCodes = Set(municipalities.lazy.filter { DesignatedCity.cityName(ofWard: $0.name) != nil }.map(\.code))
            if wardCodes != designatedCityWardCodes {
                designatedCityWardCodes = wardCodes
            }
            updateLineWidths(for: scale)
        } catch is CancellationError {
            // 新しい範囲・モードの読み込みに置き換わっただけなので何もしない。
        } catch {
            // 境界は地図の装飾で、無くても記録機能は使える。ユーザーには出さず開発者向けに残す。
            guard !Task.isCancelled else { return }
            requested = nil
            logger.error("行政区域の境界を読み込めませんでした: \(String(describing: error), privacy: .public)")
            // 形は前のままでも、太さは今の縮尺に合わせる。
            updateLineWidths(for: scale)
        }
    }

    /// 県から浮かせる縮尺(`AreaPressLevels.prefectureFirstMinimumWidthMeters`)の何割から県の形を読むか。
    /// 地図の表示範囲(`MapFullFrameRect`)と長押しで比べる表示範囲は少し違うので、手前から用意しておく。
    private static let pressablePrefectureLoadRatio = 0.8

    /// 何も省かないフィルタ。網目の線に使う(理由は`load`の読み込み箇所のコメント参照)。
    /// リポジトリはファイルごとに最初のフィルタの結果をキャッシュするので、網目の線には常にこれを渡す。
    private static let keepsEveryLine = BoundaryPieceFilter(visibleWidthMeters: 0)

    /// 読み込み中に警告が来ても、表示配列と長押しの判定に必要なデータは残す。
    func releaseUnusedMemory() async {
        discardGeometry()
        await repository.discardDecodedFiles()
    }

    private func discardGeometry() {
        pieceCache = [:]
        polylineCache = [:]
        strokePolygonCache = [:]
        designatedCityCache = [:]
        pieceChainCache = [:]
        frameNetwork = nil
    }

    /// 表示候補には画面の周囲20%も含む。移動のたびに辞書を作り直さず、余剰が増えた時だけ整理する。
    private func trimGeometry() {
        let spare = Self.offscreenAllowance
        let pieces = municipalityPieces.count + prefectureAreas.count + designatedCityOutlines.count
        if pieceCache.count > pieces + spare {
            var ids = Set(municipalityPieces.map(\.id))
            ids.formUnion(prefectureAreas.map(\.id))
            ids.formUnion(designatedCityOutlines.map(\.id))
            pieceCache = pieceCache.filter { ids.contains($0.key) }
        }
        if pieceChainCache.count > municipalityPieces.count + spare {
            let ids = Set(municipalityPieces.map(\.id))
            pieceChainCache = pieceChainCache.filter { ids.contains($0.key) }
        }
        if polylineCache.count > municipalityMeshLines.count + frameLines.count + spare {
            var ids = Set(municipalityMeshLines.map(\.id))
            ids.formUnion(frameLines.map(\.id))
            polylineCache = polylineCache.filter { ids.contains($0.key) }
        }
        let strokeCount = municipalityPieceStrokes.values.reduce(0) { $0 + $1.count }
        if strokePolygonCache.count > prefectureBorders.count + frameLines.count + strokeCount + spare {
            var ids = Set(prefectureBorders.map(\.id))
            ids.formUnion(frameLines.map(\.id))
            for strokes in municipalityPieceStrokes.values { ids.formUnion(strokes.map(\.id)) }
            strokePolygonCache = strokePolygonCache.filter { ids.contains($0.key) }
        }
    }

    private func updateLineWidths(for scale: BoundaryMapScale?) {
        guard let scale else { return }
        let widths = BoundaryLineWidths(scale: scale, current: lineWidths)
        // 同じ太さを書き戻しても地図全体の再評価が走るため、段階が変わったときだけ書き換える。
        if widths != lineWidths {
            lineWidths = widths
        }
    }

    private func loadManifestIfNeeded() async throws -> BoundaryManifest {
        if let manifest { return manifest }
        let loaded = try await repository.loadManifest()
        manifest = loaded
        return loaded
    }

    /// 読み込んだ区から、政令指定都市ごとの外周を作る。区は都道府県単位のファイルにまとまっているので、
    /// 1つの市の区は全部読み込まれているか、1つも読み込まれていないかのどちらかになる。
    private func designatedCities(from municipalities: [AdministrativeBoundary], canCache: Bool = true) -> [AdministrativeBoundary] {
        let wardsByCity = Dictionary(grouping: municipalities.compactMap { boundary in
            DesignatedCity.cityName(ofWard: boundary.name).map { (name: $0, ward: boundary) }
        }) { DesignatedCity.key(prefectureCode: $0.ward.prefectureCode, cityName: $0.name) }
        return wardsByCity.keys.sorted().compactMap { key in
            if canCache, let cached = designatedCityCache[key] { return cached }
            guard let wards = wardsByCity[key], let first = wards.first else { return nil }
            let city = AdministrativeBoundary(
                code: key, name: first.name, prefectureCode: first.ward.prefectureCode,
                polygons: DesignatedCityOutline.rings(of: wards.flatMap { $0.ward.polygons })
            )
            if canCache { designatedCityCache[key] = city }
            return city
        }
    }

    /// 読み込んだ区から、東京23区をまとめた外周を作る(1.8.0 (22))。キャッシュは政令指定都市と共有する(キーが重ならないため)。
    private func tokyoSpecialWards(from municipalities: [AdministrativeBoundary], canCache: Bool = true) -> [AdministrativeBoundary] {
        guard municipalities.contains(where: { TokyoSpecialWards.contains(code: $0.code) }) else { return [] }
        if canCache, let cached = designatedCityCache[TokyoSpecialWards.key] { return [cached] }
        guard let wards = DesignatedCityOutline.tokyoSpecialWardsBoundary(in: municipalities) else { return [] }
        if canCache { designatedCityCache[TokyoSpecialWards.key] = wards }
        return [wards]
    }

    private func makePieces(
        _ layer: BoundaryLayer,
        lod: Int,
        from boundaries: [AdministrativeBoundary],
        within searchBox: GeoBoundingBox,
        filter: BoundaryPieceFilter
    ) -> [BoundaryPiece] {
        makePieces(layer.rawValue, lod: lod, from: boundaries, within: searchBox, filter: filter)
    }

    private func makePieces(
        _ kind: String,
        lod: Int,
        from boundaries: [AdministrativeBoundary],
        within searchBox: GeoBoundingBox,
        filter: BoundaryPieceFilter
    ) -> [BoundaryPiece] {
        var pieces: [BoundaryPiece] = []
        for boundary in boundaries {
            // idとキャッシュのキーに使うので、indexは絞り込む前の並び(大きい順)の番号にする。
            for (index, polygon) in boundary.polygons.enumerated()
            where filter.shouldDraw(polygon, at: index) && polygon.boundingBox.intersects(searchBox) {
                // LODをidに含めること。含めないとLODが変わってもidが同じになり、地図側が古いLODの形を
                // 置き換えずに残す。簡略化の違う2本の線が重なり、境界の一部だけが太い帯に見える不具合が出ていた。
                let id = "lod\(lod)/\(kind)/\(boundary.code)/\(index)"
                pieces.append(cachedPiece(id: id, code: boundary.code, polygonIndex: index, for: polygon))
            }
        }
        return pieces
    }

    /// 辺の持ち主の表(`BoundaryFrameNetwork`)。読み込んだファイルの組み合わせ(`key`)が前回と同じなら使い回す。
    /// 表を作るには読み込んだ区域の辺を全部たどるので(LOD4の東京都で約3万本)、メインスレッドの外で作る。
    private func frameNetwork(
        key: String, prefectureLines: [BoundaryLine], areas: [AdministrativeBoundary], frames: [AdministrativeBoundary]
    ) async throws -> BoundaryFrameNetwork {
        if let frameNetwork, frameNetwork.key == key { return frameNetwork.network }
        let network = try await BoundaryFrameNetwork.build(prefectureLines: prefectureLines, areas: areas, frames: frames)
        try Task.checkCancellation()
        frameNetwork = (key, network)
        pieceChainCache = [:]
        return network
    }

    /// 県境・海岸線を、面する都道府県が変わるところで区切って描く区間にする。
    private func makePrefectureBorderPieces(
        lod: Int,
        from lines: [BoundaryLine],
        network: BoundaryFrameNetwork,
        within searchBox: GeoBoundingBox,
        filter: BoundaryPieceFilter
    ) -> [BoundaryStrokePiece] {
        var pieces: [BoundaryStrokePiece] = []
        for line in lines where filter.shouldDraw(line) && line.boundingBox.intersects(searchBox) {
            for chain in network.prefectureChains(of: line) {
                pieces.append(cachedStrokePiece(id: "lod\(lod)/\(line.id)/\(chain.idSuffix)", chain: chain))
            }
        }
        return pieces
    }

    /// 網目の線から、23区・政令指定都市の外周に乗る区間を抜いた線。
    /// 網目の線は省かない(理由は`load`の読み込み箇所のコメント参照)。
    private func makeMeshPieces(
        lod: Int,
        from lines: [BoundaryLine],
        network: BoundaryFrameNetwork,
        within searchBox: GeoBoundingBox
    ) -> [BoundaryLinePiece] {
        var pieces: [BoundaryLinePiece] = []
        for line in lines where line.boundingBox.intersects(searchBox) {
            for chain in network.meshChains(of: line) {
                // ファイルidにLODも含まれるが、市区町村のピースと形式を揃えるため先頭にも付ける。
                let id = "lod\(lod)/\(line.id)/\(chain.idSuffix)"
                pieces.append(BoundaryLinePiece(id: id, polyline: cachedPolyline(id: id, for: chain.coordinates)))
            }
        }
        return pieces
    }

    /// 23区・政令指定都市の外周を、県境・海岸線と重なる辺を抜いて区切った線にする(23区は県境に乗る区間も含む)。
    /// 島ごとの絞り込みは外周の塗り(`makePieces`)と同じ規則にする。
    private func makeFrameLines(
        lod: Int,
        from frames: [AdministrativeBoundary],
        network: BoundaryFrameNetwork,
        within searchBox: GeoBoundingBox,
        filter: BoundaryPieceFilter
    ) -> [BoundaryFrameLine] {
        var lines: [BoundaryFrameLine] = []
        for frame in frames {
            for ringChain in network.frameChains(of: frame) {
                let polygon = frame.polygons[ringChain.polygonIndex]
                guard filter.shouldDraw(polygon, at: ringChain.polygonIndex), polygon.boundingBox.intersects(searchBox) else { continue }
                let id = "lod\(lod)/frame/\(frame.code)/\(ringChain.idSuffix)"
                lines.append(BoundaryFrameLine(
                    stroke: cachedStrokePiece(id: id, chain: ringChain.chain),
                    polyline: cachedPolyline(id: id, for: ringChain.chain.coordinates)
                ))
            }
        }
        return lines
    }

    /// 描く市区町村のピースのうち、県境・海岸線か23区・政令指定都市の外周に面するものの線の区間(キーはピースのid)。
    private func makePieceStrokes(
        for pieces: [BoundaryPiece], from boundaries: [AdministrativeBoundary], network: BoundaryFrameNetwork
    ) -> [String: [BoundaryStrokePiece]] {
        let boundariesByCode = Dictionary(boundaries.map { ($0.code, $0) }, uniquingKeysWith: { first, _ in first })
        var strokes: [String: [BoundaryStrokePiece]] = [:]
        for piece in pieces {
            guard let boundary = boundariesByCode[piece.code], let index = piece.polygonIndex,
                  boundary.polygons.indices.contains(index) else { continue }
            let chains: [BoundaryRingChain]?
            if let cached = pieceChainCache[piece.id] {
                chains = cached
            } else {
                chains = network.pieceChains(of: boundary.polygons[index])
                pieceChainCache[piece.id] = chains
            }
            guard let chains else { continue }
            strokes[piece.id] = chains.map { ringChain in
                cachedStrokePiece(id: "\(piece.id)/stroke/\(ringChain.idSuffix)", chain: ringChain.chain)
            }
        }
        return strokes
    }

    private func cachedStrokePiece(id: String, chain: BoundaryChain) -> BoundaryStrokePiece {
        let polygon: MKPolygon
        if let cached = strokePolygonCache[id] {
            polygon = cached
        } else {
            let coordinates = BoundaryStrokePiece.tracingCoordinates(of: chain.coordinates)
            polygon = MKPolygon(coordinates: coordinates, count: coordinates.count)
            strokePolygonCache[id] = polygon
        }
        return BoundaryStrokePiece(id: id, polygon: polygon, owners: chain.label)
    }

    private func cachedPolyline(id: String, for coordinates: [CLLocationCoordinate2D]) -> MKPolyline {
        if let cached = polylineCache[id] { return cached }
        let made = MKPolyline(coordinates: coordinates, count: coordinates.count)
        polylineCache[id] = made
        return made
    }

    private func cachedPiece(id: String, code: String, polygonIndex: Int, for polygon: BoundaryPolygon) -> BoundaryPiece {
        if let cached = pieceCache[id] { return cached }
        let made = BoundaryPiece(id: id, code: code, shape: polygon, polygonIndex: polygonIndex)
        pieceCache[id] = made
        return made
    }
}

// MARK: - 表示範囲の換算

private extension MKCoordinateRegion {
    /// 画面の横幅(m)。LODの切替基準。中心の緯度で東西の距離を測る。
    var widthMeters: Double {
        let west = CLLocation(latitude: center.latitude, longitude: center.longitude - span.longitudeDelta / 2)
        let east = CLLocation(latitude: center.latitude, longitude: center.longitude + span.longitudeDelta / 2)
        return west.distance(from: east)
    }

    var boundingBox: GeoBoundingBox {
        GeoBoundingBox(
            minLongitude: center.longitude - span.longitudeDelta / 2,
            minLatitude: center.latitude - span.latitudeDelta / 2,
            maxLongitude: center.longitude + span.longitudeDelta / 2,
            maxLatitude: center.latitude + span.latitudeDelta / 2
        )
    }

    /// 上下左右それぞれ、元の範囲の`ratio`倍ぶん外側へ広げた範囲。
    func expanded(by ratio: Double) -> MKCoordinateRegion {
        MKCoordinateRegion(
            center: center,
            span: MKCoordinateSpan(
                latitudeDelta: span.latitudeDelta * (1 + ratio * 2),
                longitudeDelta: span.longitudeDelta * (1 + ratio * 2)
            )
        )
    }
}

#if DEBUG
extension MunicipalityPuzzleStore {
    func waitForBoundaryLoad() async { await loadTask?.value }

    var retainedGeometryCount: Int {
        pieceCache.count + polylineCache.count + strokePolygonCache.count
    }
}
#endif
