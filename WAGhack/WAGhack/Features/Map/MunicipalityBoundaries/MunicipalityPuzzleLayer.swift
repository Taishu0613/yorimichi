import MapKit
import SwiftUI

/// 市区町村のピースと県境を地図に敷くレイヤ。`Map { }`の中にそのまま置く。
///
/// 形は`MunicipalityPuzzleStore`から、訪問済みかどうかはSwiftDataの記録から受け取り、
/// ここで組み合わせて塗り分けるだけにする(状態は持たない)。
///
/// 線の優先(1.8.0 (27)): 県境・海岸線 > 東京23区の外周 > 政令指定都市の外周 > 区・市区町村の線(網目・訪れた区の線・現在地の縁取り)。
/// ただし23区の外周(紫・制覇で金色)を描いているあいだは、23区の外周がいちばん上になる(1.8.0 (30))。
/// 縁が重なる辺は、優先の高い線だけを1回描く。低い層の線は、高い層と重なる辺をストアで抜いてあり
/// (`BoundaryFrameNetwork`)、ここでは高い層を描いているかどうかで、低い層の区間を描くかを決める。
/// 以前(1.8.0 (24))は書く順で上下を決めていたが、MapKitが描き直しのたびに重ね順を変えることがあり、ちらついていた。
/// 同じ辺に線が2本重ならないので、ここでの書く順は見た目に影響しない(同じ優先の中の網目と訪れた区の線だけは重なるが、
/// 網目は線(`MapPolyline`)で、区の線(ポリゴンの縁取り)より必ず下に描かれる)。
///
/// 重なりの階層(`mapOverlayLevel`): 塗りも線もすべて地名ラベルより下(`.aboveRoads`)に置く。塗っても地名が読める。
/// 線(`MapPolyline`)は上の階層に置くと描かれないため、途切れた線は往復するポリゴンの縁取りで描く(`BoundaryStrokePiece`)。
///
/// 記録・脈打ちの演出(`emphasis`)は、該当する区域のスタイルを差し替えるだけで描く。ポリゴンを足したり
/// 消したりしないのは、MapKitがポリゴン1枚ごとに描画を持ち、追加・削除のたびに作り直しが走って重くなるため。
struct MunicipalityPuzzleLayer: MapContent {
    /// 今の表示範囲の市区町村のピース。描くのは訪問済み・現在地・演出中の区域だけ(`visibleMunicipalityPieces`)。
    let municipalityPieces: [BoundaryPiece]
    /// 県境・海岸線か23区・政令指定都市の外周に面するピースの線の区間(`MunicipalityPuzzleStore.municipalityPieceStrokes`)。
    /// ここにあるピースは縁取りを使わず、この区間で線を描く。
    let municipalityPieceStrokes: [String: [BoundaryStrokePiece]]
    /// 未訪問の市区町村の網目(県内の市区町村どうしの境を一筆書きにした線)。網目を描かない縮尺では空。
    /// 23区・政令指定都市の外周に乗る区間は抜いてあり、`frameLines`が引き受ける。
    ///
    /// 未訪問の区域はポリゴンを載せず、この線だけで示す。MapKitは1枚ごとに描画を持つため、
    /// 1区域1枚(穴のある区域は数枚)のポリゴンだと網目が出る縮尺で500〜600枚になり重かった。
    let municipalityMeshLines: [BoundaryLinePiece]
    /// 網目を描く縮尺か(`MunicipalityPuzzleStore.showsUnvisitedMunicipalities`)。
    /// 描かない枠の区間(`frameLines`)を、網目の代わりに網目と同じ見た目で描くかどうかに使う。
    let showsMunicipalityMesh: Bool
    /// 県境・海岸線。面する都道府県(`owners`)が変わるところで区切ってある。
    let prefectureBorders: [BoundaryStrokePiece]
    /// 都道府県の面。制覇率の塗り(`prefectureConquestLevels`)にだけ使う。
    let prefectureAreas: [BoundaryPiece]
    let visitedCodes: Set<String>
    /// 政令指定都市の外周の面。訪れた市の中を薄く塗るのに使う(線は`frameLines`)。
    let designatedCityOutlines: [BoundaryPiece]
    /// 政令指定都市の訪問状況。訪れた市は外周を縁取り、全区を訪れた市は金色にする。
    let designatedCities: DesignatedCityMapState
    /// 政令指定都市の区のコード(`MunicipalityPuzzleStore.designatedCityWardCodes`)。網目を描かない縮尺では
    /// 区のピースを描かない(`visibleMunicipalityPieces`)。空なら区も他の市区町村と同じに描く。
    var designatedCityWardCodes: Set<String> = []
    /// 東京23区(1.8.0 (22))と政令指定都市の外周の線の区間(`MunicipalityPuzzleStore.frameLines`)。
    /// 23区は区を1つでも訪れたら紫で縁取る(`TokyoSpecialWardsStyle`)。中の塗りは、まだ訪れていない区だけを
    /// 区ごとに薄い紫で塗る(1.8.0 (23)。`tokyoSpecialWardPurplePieces`参照)。
    let frameLines: [BoundaryFrameLine]
    /// 全ての市区町村を訪れた都道府県のコード。県境を金色にする(1.8.0 (27))。都道府県の制覇率の表示では
    /// `prefectureConquestLevels`の`.complete`から決めるので使わない。
    let completedPrefectureCodes: Set<String>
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
            ForEach(prefectureAreas) { area in
                let level = prefectureConquestLevels[area.code] ?? .unvisited
                let emphasizedFill = prefectureLook(for: area.code)?.fill
                MapPolygon(area.polygon)
                    .foregroundStyle(emphasizedFill?.color ?? PrefectureConquestStyle.fill(for: level))
                    .mapOverlayLevel(level: .aboveRoads)
            }
        }
        // 23区のまだ訪れていない区の薄い紫(1.8.0 (23))。線は描かない。区の境は網目の線がそのまま示す。
        ForEach(tokyoSpecialWardPurplePieces) { piece in
            MapPolygon(piece.polygon)
                .foregroundStyle(TokyoSpecialWardsStyle.fill)
                .mapOverlayLevel(level: .aboveRoads)
        }
        // 網目。線には`mapOverlayLevel`を付けない(`.aboveLabels`を付けると描かれない。`BoundaryStrokePiece`参照)。
        // 見た目は未訪問のピースの線(`MunicipalityPieceStyle`)と同じにする。
        // 一筆書きのため同じ区間を往復する部分があるが、1本の線の中の重なりは濃く見えない(iOS 26.5シミュレータで確認)。
        if prefectureConquestLevels == nil {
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
            // 縁取りで目立たせる区域(現在地)の線は縁取り(下の`currentPieces`)だけが描く。細い線と重ねないため。
            let drawsOwnLine = piece.code != outlinedCode
            let strokes = municipalityPieceStrokes[piece.id]
            BoundaryPieceContent(
                piece: piece,
                fill: style.fill,
                stroke: drawsOwnLine && strokes == nil ? style.stroke : nil,
                strokeStyle: style.strokeStyle,
                level: .aboveRoads
            )
            if drawsOwnLine, let strokes {
                ForEach(drawnLowerStrokes(strokes)) { stroke in
                    MapPolygon(stroke.polygon)
                        .foregroundStyle(.clear)
                        .stroke(style.stroke, style: BoundaryStrokePiece.tracingStyle(style.strokeStyle))
                        .mapOverlayLevel(level: .aboveRoads)
                }
            }
        }
        // 訪れた政令指定都市の中を薄く塗り、区の集まりが1つの市であることを面でも示す(線は下の`frameLines`)。
        ForEach(visitedDesignatedCityOutlines) { outline in
            MapPolygon(outline.polygon)
                .foregroundStyle(DesignatedCityStyle.fill)
                .mapOverlayLevel(level: .aboveRoads)
        }
        // 東京23区は外周の塗りを置かない(1.8.0 (23))。訪れた区のtealに紫が重なってくすむため。

        // 現在地の縁取り。一時的な目印なので、県境・23区・政令指定都市の外周と重なる辺は省く(そちらの線が描く)。
        ForEach(currentPieces) { piece in
            let emphasizedOutline = municipalityLook(for: piece.code)?.outline
            let stroke = emphasizedOutline?.paint.color ?? CurrentMunicipalityOutlineStyle.stroke
            let strokeStyle = emphasizedOutline?.strokeStyle(scaledBy: lineWidths.outlineScale)
                ?? CurrentMunicipalityOutlineStyle.strokeStyle(lineWidths)
            if let strokes = municipalityPieceStrokes[piece.id] {
                ForEach(drawnLowerStrokes(strokes)) { line in
                    MapPolygon(line.polygon)
                        .foregroundStyle(.clear)
                        .stroke(stroke, style: BoundaryStrokePiece.tracingStyle(strokeStyle))
                        .mapOverlayLevel(level: .aboveRoads)
                }
            } else {
                BoundaryPieceContent(piece: piece, fill: nil, stroke: stroke, strokeStyle: strokeStyle, level: .aboveRoads)
            }
        }
        // 23区・政令指定都市の外周。訪れた枠は枠の色(全区を訪れたら金色)で、訪れていない枠は網目と同じ見た目で描く
        // (網目からはこの区間を抜いてあるため)。網目を描かない縮尺で訪れていない枠は描かない。
        // 県境・海岸線に乗る23区の外周の区間は、23区の外周を描くときだけ描く(描かないときは県境が描く)。
        if prefectureConquestLevels == nil {
            ForEach(drawnFrameLines) { line in
                if let frameStroke = frameStroke(for: line.owners) {
                    MapPolygon(line.stroke.polygon)
                        .foregroundStyle(.clear)
                        .stroke(frameStroke, style: BoundaryStrokePiece.tracingStyle(DesignatedCityStyle.outlineStrokeStyle(lineWidths)))
                        .mapOverlayLevel(level: .aboveRoads)
                } else if showsMunicipalityMesh {
                    MapPolyline(line.polyline)
                        .stroke(meshStyle.stroke, style: meshStyle.strokeStyle)
                }
            }
        }
        // 県境・海岸線。線をなぞるポリゴンの縁取りで描く(`BoundaryStrokePiece`)。完全制覇した県に面する区間は金色、
        // 都道府県の制覇率の表示では訪れた県に面する区間を塗りと同じtealにする(以前は県の面の縁取りを上の階層に重ねていたが、
        // 灰色の県境と同じ辺に2本の線が重なるため、県境の区間そのものの色を変えるようにした。1.8.0 (27))。
        // 23区の外周を描いているあいだは、23区の外周に乗る区間を省く(紫・金の外周だけを描く。1.8.0 (30))。
        ForEach(drawnPrefectureBorders) { border in
            let look = prefectureBorderLook(for: border.owners)
            MapPolygon(border.polygon)
                .foregroundStyle(.clear)
                .stroke(look.stroke, style: BoundaryStrokePiece.tracingStyle(look.strokeStyle))
                .mapOverlayLevel(level: .aboveRoads)
        }
    }

    private var meshStyle: MunicipalityPieceStyle {
        MunicipalityPieceStyle(isVisited: false, lineWidths: lineWidths)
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

    // MARK: - 線の優先

    /// 23区を1つでも訪れたか(23区の外周を描くか)。
    private var isTokyoSpecialWardsVisited: Bool {
        !visitedCodes.isDisjoint(with: TokyoSpecialWards.codes)
    }

    /// 枠(23区・政令指定都市)の外周を描いているか。
    private func isFrameDrawn(_ key: String) -> Bool {
        key == TokyoSpecialWards.key ? isTokyoSpecialWardsVisited : designatedCities.visitedKeys.contains(key)
    }

    /// 枠の全区を訪れたか。
    private func isFrameCompleted(_ key: String) -> Bool {
        key == TokyoSpecialWards.key
            ? visitedCodes.isSuperset(of: TokyoSpecialWards.codes)
            : designatedCities.completedKeys.contains(key)
    }

    /// 23区の外周を描いているか。描いているあいだは、23区の外周が県境・海岸線より上になる(1.8.0 (30))。
    /// 外周の線(`frameLines`)は都道府県の制覇率の表示では描かないので、そのときは県境をそのまま描く。
    private var isTokyoSpecialWardsOutlineOnTop: Bool {
        prefectureConquestLevels == nil && isTokyoSpecialWardsVisited
    }

    /// 県境・海岸線の区間のうち、描くもの。23区の外周を描いているときは、それに乗る区間を省く。
    private var drawnPrefectureBorders: [BoundaryStrokePiece] {
        guard isTokyoSpecialWardsOutlineOnTop else { return prefectureBorders }
        return prefectureBorders.filter { !$0.owners.contains(TokyoSpecialWards.key) }
    }

    /// 23区・政令指定都市の外周の区間のうち、描くもの。県境・海岸線に乗る23区の外周の区間は、23区の外周を描くときだけ。
    private var drawnFrameLines: [BoundaryFrameLine] {
        guard !isTokyoSpecialWardsOutlineOnTop else { return frameLines }
        return frameLines.filter { !$0.isOnPrefectureLine }
    }

    /// 区・市区町村の線の区間のうち、描くもの。区間の乗る枠(`owners`)の外周を描いていれば、そちらに任せて省く。
    private func drawnLowerStrokes(_ strokes: [BoundaryStrokePiece]) -> [BoundaryStrokePiece] {
        strokes.filter { stroke in !stroke.owners.contains(where: isFrameDrawn) }
    }

    /// 枠の外周の区間の色。区間を持つ枠(隣り合う2つの市の境なら2つ)のどれかを全区訪れていれば金色、
    /// 訪れていれば枠の色。どれも訪れていなければnil(枠としては描かない)。
    /// 区が主役の縮尺では控えめな色にする(`BoundaryLineWidths.framesAreSubdued`)。
    private func frameStroke(for owners: Set<String>) -> Color? {
        let subdued = lineWidths.framesAreSubdued
        if owners.contains(where: isFrameCompleted) {
            return CompletedAreaStyle.frameStroke(subdued: subdued)
        }
        guard owners.contains(where: isFrameDrawn) else { return nil }
        return owners.contains(TokyoSpecialWards.key)
            ? TokyoSpecialWardsStyle.outlineStroke(subdued: subdued)
            : DesignatedCityStyle.outlineStroke(subdued: subdued)
    }

    /// 県境・海岸線の区間の見た目。`borderOwners`は区間に面する都道府県(23区の外周に乗る区間なら23区のキーも入る)。
    private func prefectureBorderLook(for borderOwners: Set<String>) -> (stroke: Color, strokeStyle: StrokeStyle) {
        let owners = borderOwners.subtracting([TokyoSpecialWards.key])
        let normalStyle = PrefectureBorderStyle.strokeStyle(lineWidths)
        guard let prefectureConquestLevels else {
            let isCompleted = !owners.isDisjoint(with: completedPrefectureCodes)
            return (isCompleted ? CompletedAreaStyle.prefectureBorder : PrefectureBorderStyle.stroke, normalStyle)
        }
        if let emphasizedOutline = owners.lazy.compactMap({ prefectureLook(for: $0)?.outline }).first {
            return (emphasizedOutline.paint.color, emphasizedOutline.strokeStyle(scaledBy: lineWidths.outlineScale))
        }
        let levels = owners.map { prefectureConquestLevels[$0] ?? .unvisited }
        if levels.contains(.complete) {
            return (CompletedAreaStyle.prefectureBorder, normalStyle)
        }
        if levels.contains(where: { $0 != .unvisited }) {
            return (PrefectureConquestStyle.outlineStroke, PrefectureConquestStyle.outlineStrokeStyle(lineWidths))
        }
        return (PrefectureBorderStyle.stroke, normalStyle)
    }

    // MARK: - 描く区域

    /// ポリゴンで描くピース。縮尺によらず訪問済みと現在地(と演出中の区域)だけ。未訪問の区域は網目の線で示す。
    /// 現在地と演出中の区域は、未訪問でもスタイルの差し替え(演出)や縁取りの下地のためにポリゴンで描く。
    ///
    /// 網目を描かない縮尺(引いた地図)では、訪れた政令指定都市の区も描かない。区は小さすぎて見分けられず、
    /// 1区ずつ塗りと線のポリゴンを載せる分だけ重くなるため。市は外周の線と薄い塗り(`visitedDesignatedCityOutlines`)で示す。
    /// 現在地と演出中の区は1枚だけで、記録の演出や縁取りに要るので、この縮尺でも描く。
    private var visibleMunicipalityPieces: [BoundaryPiece] {
        guard prefectureConquestLevels == nil else { return [] }
        let emphasizedCode = municipalityEmphasis?.code
        let hidesWards = !showsMunicipalityMesh
        return municipalityPieces.filter { piece in
            if piece.code == currentCode || piece.code == emphasizedCode { return true }
            guard visitedCodes.contains(piece.code) else { return false }
            return !(hidesWards && designatedCityWardCodes.contains(piece.code))
        }
    }

    private var visitedDesignatedCityOutlines: [BoundaryPiece] {
        guard prefectureConquestLevels == nil else { return [] }
        return designatedCityOutlines.filter { designatedCities.visitedKeys.contains($0.code) }
    }

    /// 薄い紫で塗る23区の区のピース。23区を1つでも訪れたときだけ。
    /// 現在地と演出中の区域は、その見た目(`visibleMunicipalityPieces`で描く)を優先して紫を重ねない。
    private var tokyoSpecialWardPurplePieces: [BoundaryPiece] {
        guard prefectureConquestLevels == nil, isTokyoSpecialWardsVisited else { return [] }
        let excludedCodes = Set([currentCode, municipalityEmphasis?.code].compactMap { $0 })
        let codes = TokyoSpecialWardsStyle.purpleFilledWardCodes(visitedCodes: visitedCodes, excluding: excludedCodes)
        return municipalityPieces.filter { codes.contains($0.code) }
    }

    private var currentPieces: [BoundaryPiece] {
        guard prefectureConquestLevels == nil, let outlinedCode else { return [] }
        return municipalityPieces.filter { $0.code == outlinedCode }
    }
}

extension BoundaryStrokePiece {
    /// 線をなぞるポリゴンで描くときの線。MapKitは往復する(面積0の)ポリゴンの縁取りを、同じ太さの縁取り・線の
    /// 約2倍の太さで描くため、半分にして見た目の太さを揃える(`PrefectureBorderStyle.tracingStrokeStyle`と同じ理由)。
    static func tracingStyle(_ style: StrokeStyle) -> StrokeStyle {
        var traced = style
        traced.lineWidth = style.lineWidth * 0.5
        return traced
    }
}

/// ピース1枚の塗りと縁取り。穴のあるピースは、塗りと縁取りを別のポリゴンで描く。
/// 穴のあるポリゴンの縁取りは指定より太く描かれるため(`BoundaryPiece.outlines`参照)。
private struct BoundaryPieceContent: MapContent {
    let piece: BoundaryPiece
    /// nilなら塗らず、縁取りだけを描く。
    let fill: Color?
    /// nilなら縁取りを描かない(線は別の区間で描くとき。`MunicipalityPuzzleStore.municipalityPieceStrokes`)。
    let stroke: Color?
    let strokeStyle: StrokeStyle
    let level: MKOverlayLevel

    var body: some MapContent {
        if let outlines = piece.outlines {
            // 縁取りだけの表示でも、塗りのポリゴンは透明にして置く。`if let fill`で省くと、
            // 地図上の境界がまとめて描かれなくなった(iOS 26.5シミュレータ。現在地が川越市のときに確認)。
            MapPolygon(piece.polygon)
                .foregroundStyle(fill ?? .clear)
                .mapOverlayLevel(level: level)
            if let stroke {
                ForEach(outlines) { outline in
                    MapPolygon(outline.polygon)
                        .foregroundStyle(.clear)
                        .stroke(stroke, style: strokeStyle)
                        .mapOverlayLevel(level: level)
                }
            }
        } else if let stroke {
            MapPolygon(piece.polygon)
                .foregroundStyle(fill ?? .clear)
                .stroke(stroke, style: strokeStyle)
                .mapOverlayLevel(level: level)
        } else {
            MapPolygon(piece.polygon)
                .foregroundStyle(fill ?? .clear)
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
    /// 全ての区を訪れた市の`DesignatedCity.key`(外周を金色にする。1.8.0 (27))。`visitedKeys`に含まれる。
    let completedKeys: Set<String>

    static let empty = DesignatedCityMapState(visitedKeys: [])

    init(visitedKeys: Set<String>, completedKeys: Set<String> = []) {
        self.visitedKeys = visitedKeys.union(completedKeys)
        self.completedKeys = completedKeys
    }

    init(_ cities: [DesignatedCityExploration]) {
        visitedKeys = Set(cities.filter(\.isVisited).map(\.key))
        completedKeys = Set(cities.filter(\.isComplete).map(\.key))
    }
}

/// 政令指定都市の見た目。市は外周を青(.blue)の線で縁取り、中を薄い青で塗る。
/// 区の塗り(teal)と見分けやすいよう、水色ではなくはっきりした青にしている。
/// 塗りは区の塗りや地図が透けて見える薄さに留める。
enum DesignatedCityStyle {
    /// 地図の線と、図鑑・祝福シートなど市を表すUIの色。
    static let color = Color.blue
    /// 外周の線。引いた縮尺ではっきり、区が主役の縮尺(`subdued`)では薄くする(1.8.0 (27))。
    /// ダークモードの地図では、青を同じ透明度で重ねると暗い背景に沈んで市の範囲が読めないため、少し濃くする。
    static func outlineStroke(subdued: Bool) -> Color {
        subdued ? subduedOutlineStroke : clearOutlineStroke
    }
    private static let clearOutlineStroke = MapOverlayColor.adaptiveOpacity(.systemBlue, light: 0.8, dark: 0.92)
    private static let subduedOutlineStroke = MapOverlayColor.adaptiveOpacity(.systemBlue, light: 0.42, dark: 0.58)
    static let fill = MapOverlayColor.adaptiveOpacity(.systemBlue, light: 0.15, dark: 0.22)
    /// 23区の外周も同じ太さ(`BoundaryLineWidths.designatedCityOutline`。縮尺で主役を替える)。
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
    /// 外周の線。政令指定都市(`DesignatedCityStyle.outlineStroke`)と同じく、区が主役の縮尺では薄くする。
    /// ダークモードの地図では暗い背景に沈むため、政令指定都市と同じく少し濃くする。
    static func outlineStroke(subdued: Bool) -> Color {
        subdued ? subduedOutlineStroke : clearOutlineStroke
    }
    private static let clearOutlineStroke = MapOverlayColor.adaptiveOpacity(.systemPurple, light: 0.85, dark: 0.95)
    private static let subduedOutlineStroke = MapOverlayColor.adaptiveOpacity(.systemPurple, light: 0.45, dark: 0.62)
    static let fill = MapOverlayColor.adaptiveOpacity(.systemPurple, light: 0.15, dark: 0.24)
    /// 都道府県のページの「東京23区」の分類など、23区を表すUIの色(1.8.0 (31))。
    static let listColor = Color.purple

    /// 薄い紫で塗る区のコード。23区を1つも訪れていなければ空(外周の縁取りと同じく、強調そのものを出さない)。
    /// 訪れた区はtealだけで塗るので含めない。`excludedCodes`(現在地・演出中の区域)は、その見た目を優先して含めない。
    static func purpleFilledWardCodes(visitedCodes: Set<String>, excluding excludedCodes: Set<String> = []) -> Set<String> {
        guard !visitedCodes.isDisjoint(with: TokyoSpecialWards.codes) else { return [] }
        return TokyoSpecialWards.codes.subtracting(visitedCodes).subtracting(excludedCodes)
    }
}

/// 制覇した区域の線の金色(1.8.0 (27))。全区を訪れた政令指定都市・東京23区の外周と、全ての市区町村を訪れた都道府県の県境を、
/// 同じ金色にして「制覇」を地図の上で揃えて示す。色はバッジのゴールド(`BadgeRank.gold`)に寄せている。
/// ライトの地図では明るい金が背景に溶けるので少し濃く、ダークでは明るくする。
enum CompletedAreaStyle {
    private static let gold = UIColor { @Sendable traits in
        traits.userInterfaceStyle == .dark
            ? UIColor(red: 0.98, green: 0.78, blue: 0.26, alpha: 1)
            : UIColor(red: 0.86, green: 0.61, blue: 0.04, alpha: 1)
    }
    /// 県境の金色。灰色の県境(`PrefectureBorderStyle.stroke`)と同じく不透明にする。
    static let prefectureBorder = Color(uiColor: gold)

    /// 政令指定都市・23区の外周の金色。区が主役の縮尺(`subdued`)では、青・紫と同じく薄くする。
    static func frameStroke(subdued: Bool) -> Color {
        subdued ? subduedFrameStroke : clearFrameStroke
    }
    private static let clearFrameStroke = MapOverlayColor.adaptiveOpacity(gold, light: 0.95, dark: 1)
    private static let subduedFrameStroke = MapOverlayColor.adaptiveOpacity(gold, light: 0.55, dark: 0.7)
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
    static let stroke = Color(uiColor: UIColor { @Sendable traits in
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
// MapKit は描画用のキューでも色を解決する。動的な色のクロージャに MainActor を引き継がせない。
enum MapOverlayColor {
    static func adaptiveOpacity(_ base: UIColor, light: CGFloat, dark: CGFloat) -> Color {
        Color(uiColor: UIColor { @Sendable traits in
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
