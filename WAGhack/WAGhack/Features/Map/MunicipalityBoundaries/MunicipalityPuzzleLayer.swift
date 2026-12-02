import MapKit
import SwiftUI

/// 市区町村のピースと県境を地図に敷くレイヤ。`Map { }`の中にそのまま置く。
///
/// 形は`MunicipalityPuzzleStore`から、訪問済みかどうかはSwiftDataの記録から受け取り、
/// ここで組み合わせて塗り分けるだけにする(状態は持たない)。
///
/// 重なりの階層(`mapOverlayLevel`):
/// - 下(`.aboveRoads`、地名ラベルより下): 未訪問の市区町村の網目(線)、訪問済みの市区町村のピースの塗りと細い線、
///   訪れた政令指定都市の薄い塗り、または都道府県の制覇率の塗り。塗っても地名が読める。
///   網目の線(`MapPolyline`)と県境・海岸線もこの階層に置く(線は上の階層に置くと描かれないため。`BoundaryStrokePiece`参照)。
///   同じ階層の中では後に書いたものが上に重なる。網目は最初に書き、訪問済みの線や県境の下に来るようにしている。
/// - 現在地の縁取り、訪れた政令指定都市・東京23区の外周も下の階層に置き、県境の線より先に書く(1.8.0 (24))。
///   縁が重なったところでは大きな枠組みの線を上に見せるため。上から 県境 > 23区・政令指定都市の外周 > 現在地の縁取り >
///   区・市区町村の線。県境は線をなぞるポリゴン(`BoundaryStrokePiece`)にして、ポリゴンどうし書いた順で重ねる。
/// - 上(`.aboveLabels`): 都道府県の制覇率の表示での県の縁取りだけ。
///
/// 記録・脈打ちの演出(`emphasis`)は、該当する区域のスタイルを差し替えるだけで描く。ポリゴンを足したり
/// 消したりしないのは、MapKitがポリゴン1枚ごとに描画を持ち、追加・削除のたびに作り直しが走って重くなるため。
struct MunicipalityPuzzleLayer: MapContent {
    /// 今の表示範囲の市区町村のピース。描くのは訪問済み・現在地・演出中の区域だけ(`visibleMunicipalityPieces`)。
    let municipalityPieces: [BoundaryPiece]
    /// 未訪問の市区町村の網目(県内の市区町村どうしの境を一筆書きにした線)。網目を描かない縮尺では空。
    ///
    /// 未訪問の区域はポリゴンを載せず、この線だけで示す。MapKitは1枚ごとに描画を持つため、
    /// 1区域1枚(穴のある区域は数枚)のポリゴンだと網目が出る縮尺で500〜600枚になり重かった。
    let municipalityMeshLines: [BoundaryLinePiece]
    let prefectureBorders: [BoundaryStrokePiece]
    /// 都道府県の面。制覇率の塗り(`prefectureConquestLevels`)にだけ使う。
    let prefectureAreas: [BoundaryPiece]
    let visitedCodes: Set<String>
    /// 政令指定都市の外周(`MunicipalityPuzzleStore.designatedCityOutlines`)。
    let designatedCityOutlines: [BoundaryPiece]
    /// 政令指定都市の訪問状況。訪れた市は外周を縁取る。
    let designatedCities: DesignatedCityMapState
    /// 東京23区をまとめた外周(`MunicipalityPuzzleStore.tokyoSpecialWardsOutlines`、1.8.0 (22))。
    /// 区を1つでも訪れたら外周を紫で縁取る(`TokyoSpecialWardsStyle`)。中の塗りは、まだ訪れていない区だけを
    /// 区ごとに薄い紫で塗る(1.8.0 (23)。`tokyoSpecialWardPurplePieces`参照)。
    let tokyoSpecialWardsOutlines: [BoundaryPiece]
    /// 現在地の市区町村。「次にはめるピース」として縁取りで目立たせる。
    let currentCode: String?
    /// 都道府県コードごとの塗りの段階。nilでなければ都道府県の制覇率で塗る表示になり、市区町村のピースは描かない。
    /// ストアの読み込みが切り替わるまでの一瞬も古いピースが混ざらないよう、ここで明示的に描き分ける。
    let prefectureConquestLevels: [String: PrefectureConquestLevel]?
    /// 演出中の区域と見た目(`MapAreaEffectController`が持つ)。nilなら全区域が通常の見た目。
    let emphasis: MunicipalityEmphasis?
    /// 今の縮尺での線の太さ。寄るほど太く、引くほど細くする(`BoundaryLineWidths`参照)。
    let lineWidths: BoundaryLineWidths

    var body: some MapContent {
        if let prefectureConquestLevels {
            // 塗りは地名より下の階層に置き、線は下の県境のForEachに任せる(塗りと線で階層を分ける理由は型のコメント参照)。
            ForEach(prefectureAreas) { area in
                let level = prefectureConquestLevels[area.code] ?? .unvisited
                let emphasizedFill = prefectureLook(for: area.code)?.fill
                MapPolygon(area.polygon)
                    .foregroundStyle(emphasizedFill?.color ?? PrefectureConquestStyle.fill(for: level))
                    .mapOverlayLevel(level: .aboveRoads)
            }
        }
        // 23区のまだ訪れていない区の薄い紫(1.8.0 (23))。網目より先(下)に置き、隣どうしの区の継ぎ目を網目の線で覆う。
        // 線は描かない。区の境は網目の線がそのまま示すので、未訪問の区の見た目(網目の線)は変わらない。
        ForEach(tokyoSpecialWardPurplePieces) { piece in
            MapPolygon(piece.polygon)
                .foregroundStyle(TokyoSpecialWardsStyle.fill)
                .mapOverlayLevel(level: .aboveRoads)
        }
        // 網目は訪問済みのピースより先(下)に置く。訪問済みのtealの線と県境が網目の上に見えるようにするため。
        // 線には`mapOverlayLevel`を付けない(`.aboveLabels`を付けると描かれない。`BoundaryStrokePiece`参照)。
        // 見た目は未訪問のピースの線(`MunicipalityPieceStyle`)と同じにする。
        // 一筆書きのため同じ区間を往復する部分があるが、1本の線の中の重なりは濃く見えない(iOS 26.5シミュレータで確認)。
        if prefectureConquestLevels == nil {
            let meshStyle = MunicipalityPieceStyle(isVisited: false, lineWidths: lineWidths)
            ForEach(municipalityMeshLines) { line in
                MapPolyline(line.polyline)
                    .stroke(meshStyle.stroke, style: meshStyle.strokeStyle)
            }
        }
        ForEach(visibleMunicipalityPieces) { piece in
            let style = MunicipalityPieceStyle(
                isVisited: visitedCodes.contains(piece.code),
                lineWidths: lineWidths,
                emphasis: municipalityLook(for: piece.code)
            )
            BoundaryPieceContent(
                piece: piece, fill: style.fill, stroke: style.stroke, strokeStyle: style.strokeStyle, level: .aboveRoads
            )
        }
        // 訪れた政令指定都市の中を薄く塗り、区の集まりが1つの市であることを面でも示す。
        // 区のピースより後(上)に置き、地名が隠れないよう塗りは下の階層にする(外周の線は下で別に描く)。
        ForEach(visitedDesignatedCityOutlines) { outline in
            MapPolygon(outline.polygon)
                .foregroundStyle(DesignatedCityStyle.fill)
                .mapOverlayLevel(level: .aboveRoads)
        }
        // 東京23区は外周の塗りを置かない(1.8.0 (23))。政令指定都市のように外周全体を塗ると、訪れた区のtealに紫が重なって
        // くすんだ色になるため。代わりにまだ訪れていない区だけを紫で塗る(網目の前の`tokyoSpecialWardPurplePieces`)。

        // ここから県境までは、縁が重なったときに大きな枠組みの線が上に見える順に書く(1.8.0 (24)。型のコメント参照)。
        // 現在地の縁取りは一時的な目印なので見えるようにはするが、市や23区の外周・県境と重なる辺ではそちらの色を優先する。
        ForEach(currentPieces) { piece in
            let emphasizedOutline = municipalityLook(for: piece.code)?.outline
            BoundaryPieceContent(
                piece: piece,
                fill: nil,
                stroke: emphasizedOutline?.paint.color ?? CurrentMunicipalityOutlineStyle.stroke,
                strokeStyle: emphasizedOutline?.strokeStyle(scaledBy: lineWidths.outlineScale)
                    ?? CurrentMunicipalityOutlineStyle.strokeStyle(lineWidths),
                level: .aboveRoads
            )
        }
        // 区の線より太い別の色で市(23区)の外周を囲み、区の集まりが1つの市であることを示す。
        ForEach(visitedDesignatedCityOutlines) { outline in
            BoundaryPieceContent(
                piece: outline,
                fill: nil,
                stroke: DesignatedCityStyle.outlineStroke,
                strokeStyle: DesignatedCityStyle.outlineStrokeStyle(lineWidths),
                level: .aboveRoads
            )
        }
        ForEach(visitedTokyoSpecialWardsOutlines) { outline in
            BoundaryPieceContent(
                piece: outline,
                fill: nil,
                stroke: TokyoSpecialWardsStyle.outlineStroke,
                strokeStyle: DesignatedCityStyle.outlineStrokeStyle(lineWidths),
                level: .aboveRoads
            )
        }
        // 県境は線をなぞるポリゴンの縁取りで描き(`BoundaryStrokePiece`)、市・23区の外周と現在地の縁取りより後に書いて、
        // 重なった辺では県境の色が上に来るようにする(1.8.0 (24))。地名より下の階層のままにする。
        ForEach(prefectureBorders) { border in
            MapPolygon(border.polygon)
                .foregroundStyle(.clear)
                .stroke(PrefectureBorderStyle.stroke, style: PrefectureBorderStyle.tracingStrokeStyle(lineWidths))
                .mapOverlayLevel(level: .aboveRoads)
        }
        // 塗られた(訪問済みの)都道府県の縁取り。灰色の県境の上に重ねて、縁も塗りと同じ色にする。
        // 県境の線は隣県と共有の1本なので、そちらの色を変えずに面の縁取りを上の階層に足している。
        // 縁取りだけのポリゴンは`.aboveLabels`でも描ける(現在地の縁取りと同じ方法)。
        ForEach(visitedPrefectureAreas) { area in
            let emphasizedOutline = prefectureLook(for: area.code)?.outline
            BoundaryPieceContent(
                piece: area,
                fill: nil,
                stroke: emphasizedOutline?.paint.color ?? PrefectureConquestStyle.outlineStroke,
                strokeStyle: emphasizedOutline?.strokeStyle(scaledBy: lineWidths.outlineScale)
                    ?? PrefectureConquestStyle.outlineStrokeStyle(lineWidths),
                level: .aboveLabels
            )
        }
    }

    /// 縁取りで目立たせる市区町村。誘いシートからの保存中は現在地(`currentCode`)が一旦nilになるため、
    /// 演出中の区域で代わりに縁取りを保ち、保存の途中で縁取りが消えて見えないようにする。
    private var outlinedCode: String? {
        currentCode ?? municipalityEmphasis?.code
    }

    private var municipalityEmphasis: MunicipalityEmphasis? {
        emphasis?.scope == .municipality ? emphasis : nil
    }

    private func municipalityLook(for code: String) -> MapAreaEffectLook? {
        guard let municipalityEmphasis, municipalityEmphasis.code == code else { return nil }
        return municipalityEmphasis.look
    }

    private func prefectureLook(for code: String) -> MapAreaEffectLook? {
        guard let emphasis, emphasis.scope == .prefecture, emphasis.code == code else { return nil }
        return emphasis.look
    }

    /// ポリゴンで描くピース。縮尺によらず訪問済みと現在地(と演出中の区域)だけ。未訪問の区域は網目の線で示す。
    /// 現在地と演出中の区域は、未訪問でもスタイルの差し替え(演出)や縁取りの下地のためにポリゴンで描く。
    private var visibleMunicipalityPieces: [BoundaryPiece] {
        guard prefectureConquestLevels == nil else { return [] }
        let emphasizedCode = municipalityEmphasis?.code
        return municipalityPieces.filter { piece in
            visitedCodes.contains(piece.code) || piece.code == currentCode || piece.code == emphasizedCode
        }
    }

    /// 制覇率の表示で塗られる(未訪問以外の)都道府県。
    private var visitedPrefectureAreas: [BoundaryPiece] {
        guard let prefectureConquestLevels else { return [] }
        return prefectureAreas.filter { area in
            let level = prefectureConquestLevels[area.code] ?? .unvisited
            return level != .unvisited
        }
    }

    private var visitedDesignatedCityOutlines: [BoundaryPiece] {
        guard prefectureConquestLevels == nil else { return [] }
        return designatedCityOutlines.filter { designatedCities.visitedKeys.contains($0.code) }
    }

    /// 23区を1つでも訪れていれば、23区の外周(表示範囲にあれば)。
    private var visitedTokyoSpecialWardsOutlines: [BoundaryPiece] {
        guard prefectureConquestLevels == nil, !tokyoSpecialWardsOutlines.isEmpty,
              !visitedCodes.isDisjoint(with: TokyoSpecialWards.codes) else { return [] }
        return tokyoSpecialWardsOutlines
    }

    /// 薄い紫で塗る23区の区のピース。外周を縁取るとき(`visitedTokyoSpecialWardsOutlines`と同じ条件)だけ。
    /// 現在地と演出中の区域は、その見た目(`visibleMunicipalityPieces`で描く)を優先して紫を重ねない。
    private var tokyoSpecialWardPurplePieces: [BoundaryPiece] {
        guard !visitedTokyoSpecialWardsOutlines.isEmpty else { return [] }
        let excludedCodes = Set([currentCode, municipalityEmphasis?.code].compactMap { $0 })
        let codes = TokyoSpecialWardsStyle.purpleFilledWardCodes(visitedCodes: visitedCodes, excluding: excludedCodes)
        return municipalityPieces.filter { codes.contains($0.code) }
    }

    private var currentPieces: [BoundaryPiece] {
        guard prefectureConquestLevels == nil, let outlinedCode else { return [] }
        return municipalityPieces.filter { $0.code == outlinedCode }
    }
}

/// ピース1枚の塗りと縁取り。穴のあるピースは、塗りと縁取りを別のポリゴンで描く。
/// 穴のあるポリゴンの縁取りは指定より太く描かれるため(`BoundaryPiece.outlines`参照)。
private struct BoundaryPieceContent: MapContent {
    let piece: BoundaryPiece
    /// nilなら塗らず、縁取りだけを描く。
    let fill: Color?
    let stroke: Color
    let strokeStyle: StrokeStyle
    let level: MKOverlayLevel

    var body: some MapContent {
        if let outlines = piece.outlines {
            // 縁取りだけの表示でも、塗りのポリゴンは透明にして置く。`if let fill`で省くと、
            // 地図上の境界がまとめて描かれなくなった(iOS 26.5シミュレータ。現在地が川越市のときに確認)。
            MapPolygon(piece.polygon)
                .foregroundStyle(fill ?? .clear)
                .mapOverlayLevel(level: level)
            ForEach(outlines) { outline in
                MapPolygon(outline.polygon)
                    .foregroundStyle(.clear)
                    .stroke(stroke, style: strokeStyle)
                    .mapOverlayLevel(level: level)
            }
        } else {
            MapPolygon(piece.polygon)
                .foregroundStyle(fill ?? .clear)
                .stroke(stroke, style: strokeStyle)
                .mapOverlayLevel(level: level)
        }
    }
}

/// 市区町村のピースの見た目。集めたピースはテーマ色で埋め、まだのピースは塗らずに薄い灰色の線だけで示す。
/// 未訪問を灰色で塗ると地図全体がくすんで見えるため、塗りは訪問済みだけにしている。
struct MunicipalityPieceStyle {
    let fill: Color
    let stroke: Color
    let lineWidth: CGFloat

    /// 継ぎ目は丸める(理由は`PrefectureBorderStyle.strokeStyle`と同じ)。
    var strokeStyle: StrokeStyle {
        StrokeStyle(lineWidth: lineWidth, lineCap: .round, lineJoin: .round)
    }

    /// - Parameter emphasis: 演出中の見た目。指定された項目だけ通常の見た目より優先する。
    ///   演出の線の太さは以前の固定値を基準に書かれているため、今の縮尺の太さに合わせて拡大する。
    init(isVisited: Bool, lineWidths: BoundaryLineWidths, emphasis: MapAreaEffectLook? = nil) {
        // 訪問済みの色は、アプリのテーマ色(.teal。進捗カードやタブのtintと同じ)に揃える。
        // 未開拓は塗らず、線も地図の邪魔にならない薄さにする。
        let normalFill: Color = isVisited ? .teal.opacity(0.35) : .clear
        let normalStroke: Color = isVisited ? .teal.opacity(0.9) : Self.unvisitedStroke
        fill = emphasis?.fill?.color ?? normalFill
        stroke = emphasis?.pieceStroke?.paint.color ?? normalStroke
        // 訪問済みも未訪問と同じ太さ。訪問済みは塗りで分かる。県境より常に細く、県境との区別は太さと色
        // (県境は不透明の灰色、こちらは半透明)の両方で付く。
        lineWidth = emphasis?.pieceStroke.map { CGFloat($0.width * lineWidths.pieceStrokeScale) } ?? lineWidths.municipalityLine
    }

    /// 未訪問のピースの線。ダークモードの地図は背景が暗く、ライトと同じ薄さでは線がほとんど見えないため少し濃くする。
    /// それでも県境(不透明・太い)よりは控えめに留め、太さと濃さの序列は崩さない。
    static let unvisitedStroke = MapOverlayColor.adaptiveOpacity(.systemGray, light: 0.35, dark: 0.5)
}

/// 都道府県の制覇率の塗り。市区町村のピースと同じく、未訪問は塗らず、訪問済みはテーマ色(.teal)にして
/// 「市区町村パズルを県単位で見たもの」と感じられるようにする。段階が上がるほどtealを濃くする(色相は変えない)。
/// 色相を段階ごとに変えないのは、色覚の個人差に左右されず「濃い=たくさん回った」と読めるようにするため。
enum PrefectureConquestStyle {
    static func fill(for level: PrefectureConquestLevel) -> Color {
        fillPaint(for: level).color
    }

    /// 塗りの色を数値のまま返す。記録の演出(`MapAreaEffectTimeline.prefectureLevelUp`)が、
    /// 新しい段階の濃さを基準に一時的に濃くするために使う。
    static func fillPaint(for level: PrefectureConquestLevel) -> MapAreaPaint {
        switch level {
        // 市区町村の未訪問ピース(`MunicipalityPieceStyle`)と同じく塗らない。
        case .unvisited: .clear
        case .started: .teal(0.15)
        case .quarter: .teal(0.27)
        case .half: .teal(0.39)
        case .threeQuarters: .teal(0.51)
        // 上限は地名ラベルの下とはいえ、道路や地形が読める程度に留める。
        case .complete: .teal(0.65)
        }
    }

    /// 塗られた都道府県の縁の色。段階によらず一定にし、訪問済み市区町村の線(`MunicipalityPieceStyle`)と揃える。
    static let outlineStroke = Color.teal.opacity(0.9)
    /// 太さは灰色の県境(`PrefectureBorderStyle`)と同じにして、下の灰色がはみ出して見えないようにする。
    static func outlineStrokeStyle(_ lineWidths: BoundaryLineWidths) -> StrokeStyle {
        StrokeStyle(lineWidth: lineWidths.prefectureBorder, lineCap: .round, lineJoin: .round)
    }
}

/// 政令指定都市の地図上の訪問状況。`MunicipalityPuzzleLayer`が描き分けに使う。
struct DesignatedCityMapState {
    /// 区を1つでも訪れた市の`DesignatedCity.key`。
    let visitedKeys: Set<String>

    static let empty = DesignatedCityMapState(visitedKeys: [])

    init(visitedKeys: Set<String>) {
        self.visitedKeys = visitedKeys
    }

    init(_ cities: [DesignatedCityExploration]) {
        visitedKeys = Set(cities.filter(\.isVisited).map(\.key))
    }
}

/// 政令指定都市の見た目。市は外周を青(.blue)の線で縁取り、中を薄い青で塗る。
/// 区の塗り(teal)と見分けやすいよう、水色ではなくはっきりした青にしている。
/// 塗りは区の塗りや地図が透けて見える薄さに留める。外周も半透明にして、線が硬く目立ちすぎないようにする。
enum DesignatedCityStyle {
    /// 地図の線と、図鑑・祝福シートなど市を表すUIの色。
    static let color = Color.blue
    /// ダークモードの地図では、青を同じ透明度で重ねると暗い背景に沈んで市の範囲が読めないため、少し濃くする。
    static let outlineStroke = MapOverlayColor.adaptiveOpacity(.systemBlue, light: 0.55, dark: 0.75)
    static let fill = MapOverlayColor.adaptiveOpacity(.systemBlue, light: 0.15, dark: 0.22)
    /// 区の線(`municipalityLine`)より太く、県境より細い(`BoundaryLineWidths.designatedCityOutline`)。
    static func outlineStrokeStyle(_ lineWidths: BoundaryLineWidths) -> StrokeStyle {
        StrokeStyle(lineWidth: lineWidths.designatedCityOutline, lineCap: .round, lineJoin: .round)
    }
}

/// 東京23区の見た目(1.8.0 (22))。外周の線は政令指定都市(`DesignatedCityStyle`)と同じ描き方で、色だけを紫(.purple)にする。
/// 政令指定都市の青、区の塗りのtealと見分けられるよう、システムの紫を使う。線の太さは政令指定都市と同じ。
///
/// 塗りは外周全体ではなく、まだ訪れていない区だけに置く(1.8.0 (23))。訪れた区のtealに紫を重ねると
/// 色が混ざって灰色がかった濁った色に見えたため、tealと紫が同じ場所に重ならないようにしている。
enum TokyoSpecialWardsStyle {
    /// ダークモードの地図では暗い背景に沈むため、政令指定都市と同じく少し濃くする。
    static let outlineStroke = MapOverlayColor.adaptiveOpacity(.systemPurple, light: 0.6, dark: 0.8)
    static let fill = MapOverlayColor.adaptiveOpacity(.systemPurple, light: 0.15, dark: 0.24)

    /// 薄い紫で塗る区のコード。23区を1つも訪れていなければ空(外周の縁取りと同じく、強調そのものを出さない)。
    /// 訪れた区はtealだけで塗るので含めない。`excludedCodes`(現在地・演出中の区域)は、その見た目を優先して含めない。
    static func purpleFilledWardCodes(visitedCodes: Set<String>, excluding excludedCodes: Set<String> = []) -> Set<String> {
        guard !visitedCodes.isDisjoint(with: TokyoSpecialWards.codes) else { return [] }
        return TokyoSpecialWards.codes.subtracting(visitedCodes).subtracting(excludedCodes)
    }
}

/// 現在地の市区町村の縁取り。訪問の有無にかかわらず示す。色は現在地カード・選択中ピンの.tealと揃える。
enum CurrentMunicipalityOutlineStyle {
    static let stroke = Color.teal
    static func strokeStyle(_ lineWidths: BoundaryLineWidths) -> StrokeStyle {
        StrokeStyle(lineWidth: lineWidths.currentOutline, lineCap: .round, lineJoin: .round)
    }
}

/// 県境・海岸線の見た目。市区町村の線(半透明の薄いグレー)とは、太さ(市区町村の線の2倍前後)と濃さ(不透明の灰色)で区別する。
/// 濃さで差をつけすぎると地図が重たく見えるため、濃さは控えめにして太さの差を主な手がかりにしている。
enum PrefectureBorderStyle {
    /// 不透明にしておく。県境の線データは1本の県境を1回だけ持つが、線の端どうしはわずかに重なるため、
    /// 半透明だと重なった点だけ濃く見える。灰色にほのかに水色を混ぜ、灰色の市区町村の線と見分けやすくしている。
    static let stroke = Color(uiColor: UIColor { traits in
        traits.userInterfaceStyle == .dark
            ? UIColor(red: 0.42, green: 0.56, blue: 0.63, alpha: 1)
            : UIColor(red: 0.50, green: 0.63, blue: 0.70, alpha: 1)
    })
    /// 継ぎ目は必ず丸める。既定(miter)だと、簡略化で生じた鋭角の頂点から線がトゲ状に長く伸びる。
    /// 太さは縮尺で変える。全国表示で太いと小さな県が線で塗りつぶされて見えるため、引くほど細くする
    /// (`BoundaryLineWidths.prefectureBorderRange`)。
    static func strokeStyle(_ lineWidths: BoundaryLineWidths) -> StrokeStyle {
        StrokeStyle(lineWidth: lineWidths.prefectureBorder, lineCap: .round, lineJoin: .round)
    }

    /// 線をなぞるポリゴン(`BoundaryStrokePiece`)で描くときの線。MapKitは往復する(面積0の)ポリゴンの縁取りを、
    /// 同じ太さの線(`MKPolyline`)の約2倍の太さで描くため、半分にして見た目の太さを線のときと揃える
    /// (iOS 26.5シミュレータで、多摩川の県境を以前の線と並べて確認)。
    static func tracingStrokeStyle(_ lineWidths: BoundaryLineWidths) -> StrokeStyle {
        StrokeStyle(lineWidth: lineWidths.prefectureBorder * 0.5, lineCap: .round, lineJoin: .round)
    }
}

/// 地図に重ねる色を、ライト・ダークで透明度だけ変えて作る。
/// 暗い地図の上では同じ透明度の線や塗りが沈んで見えるため、ダークモードだけ少し濃くしたいときに使う。
/// 色そのもの(システムカラー)はモードに合わせてiOSが切り替えるので、ここでは透明度だけを決める。
enum MapOverlayColor {
    static func adaptiveOpacity(_ base: UIColor, light: CGFloat, dark: CGFloat) -> Color {
        Color(uiColor: UIColor { traits in
            let opacity = traits.userInterfaceStyle == .dark ? dark : light
            return base.resolvedColor(with: traits).withAlphaComponent(opacity)
        })
    }
}

// MARK: - 演出の値からSwiftUIの見た目への変換

extension MapAreaPaint {
    var color: Color {
        switch tint {
        case .teal: .teal.opacity(opacity)
        case .gray: .gray.opacity(opacity)
        }
    }
}

extension MapAreaStroke {
    /// 継ぎ目は丸める(理由は`PrefectureBorderStyle.strokeStyle`と同じ)。
    /// `scale`は縮尺に合わせた倍率(`BoundaryLineWidths.outlineScale`)。
    func strokeStyle(scaledBy scale: Double) -> StrokeStyle {
        StrokeStyle(lineWidth: width * scale, lineCap: .round, lineJoin: .round)
    }
}
