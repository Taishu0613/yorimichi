import CoreLocation

/// 地図の線の「重なる辺は優先の高い線だけで1回描く」ための、辺の持ち主の表(1.8.0 (27))。
///
/// 地図には 県境・海岸線 > 東京23区の外周 > 政令指定都市の外周 > 区・市区町村の線(網目・訪れた区の線・現在地の縁取り)
/// の順に優先がある。以前(1.8.0 (24))は書く順で上下を決めていたが、同じ辺に2本の線が重なると、MapKitがタイルごと・
/// 描き直しごとに重ね順を変えることがあり、多摩川や23区の縁で色がちらついた。そこで重ねる順に頼らず、
/// 低い層の線から高い層と重なる辺を形の段階で抜き、どの辺も1本の線でしか描かれないようにする。
///
/// 境界データは全国を1つのトポロジーとして簡略化しているので、同じ境は県境線・網目の線・各市区町村のポリゴンで
/// まったく同じ頂点を持つ(`BoundaryData`のREADME。県境線と網目の線は辺を共有せず、2つで市区町村の全ての辺を覆う)。
/// そのため辺は頂点の完全一致で突き合わせられる。
///
/// 例外として、東京23区の外周を描いているあいだ(区を1つでも訪れ、市区町村の表示のとき)は、23区の外周が県境・海岸線よりも
/// 上になる(1.8.0 (30)、ユーザーの指定)。多摩川(神奈川との県境)・埼玉との県境・東京湾の海岸線に乗る23区の外周の辺は、
/// 23区の外周(`frameChains`)と県境(`prefectureChains`)の両方に、23区のキー(`TokyoSpecialWards.key`)付きで入れておく。
/// 描く側は、23区の外周を描くなら県境からその区間を省き、描かないなら外周からその区間を省く(県境が切れずに残る)。
/// どちらにするかは訪問状況だけで決まるので、表を作り直さずに切り替えられる。
///
/// 表は読み込んだファイルの組み合わせごとに1回作る(`MunicipalityPuzzleStore`)。訪問状況には依存しない
/// (訪れたかどうかで変わるのは、どの線をどの色で描くかだけ。`MunicipalityPuzzleLayer`)。
nonisolated struct BoundaryFrameNetwork: Sendable {
    /// 県境・海岸線にも乗る23区の外周の区間のラベルに、23区のキーと一緒に入れる印(`frameChains`)。
    /// 枠のキー・都道府県コードと重ならない文字列にしてある。
    static let prefectureLineLabel = "@県境"

    /// 県境・海岸線の辺と、その辺に面する都道府県のコード(県境なら2つ、海岸線なら1つ)。
    private let prefectureEdgeOwners: [BoundaryEdgeKey: Set<String>]
    /// 23区・政令指定都市の外周のうち、県境・海岸線でない辺と、その辺を外周に持つ枠のキー
    /// (`TokyoSpecialWards.key`か`DesignatedCity.key`)。隣り合う2つの市の境なら2つ入る。
    private let frameEdgeOwners: [BoundaryEdgeKey: Set<String>]
    /// 東京23区の外周のうち、県境・海岸線に乗る辺(1.8.0 (30))。
    private let tokyoSpecialWardsPrefectureEdges: Set<BoundaryEdgeKey>

    /// - Parameters:
    ///   - prefectureLines: 読み込んだ県境・海岸線(描く・描かないの絞り込み前の全部)。
    ///   - areas: 県境に面する都道府県を調べるための区域(市区町村か都道府県)。`prefectureCode`を使う。
    ///   - frames: 23区・政令指定都市の外周(`DesignatedCityOutline`で作ったもの。`code`が枠のキー)。
    init(prefectureLines: [BoundaryLine], areas: [AdministrativeBoundary], frames: [AdministrativeBoundary]) {
        self.init(prefectureLines: prefectureLines, areas: areas, frames: frames, checkCancellation: {})
    }

    /// 同じタスクのままメインアクターを離れ、地図の移動で不要になった計算を途中で止める。
    @concurrent
    static func build(prefectureLines: [BoundaryLine], areas: [AdministrativeBoundary], frames: [AdministrativeBoundary]) async throws -> Self {
        try Task.checkCancellation()
        return try Self(prefectureLines: prefectureLines, areas: areas, frames: frames, checkCancellation: {
            try Task.checkCancellation()
        })
    }

    private init(
        prefectureLines: [BoundaryLine], areas: [AdministrativeBoundary], frames: [AdministrativeBoundary],
        checkCancellation: () throws -> Void
    ) rethrows {
        var prefectureOwners: [BoundaryEdgeKey: Set<String>] = [:]
        for line in prefectureLines {
            try checkCancellation()
            for edge in BoundaryEdgeKey.edges(of: line.coordinates) {
                prefectureOwners[edge] = []
            }
        }
        for area in areas {
            try checkCancellation()
            for polygon in area.polygons {
                for ring in [polygon.exterior] + polygon.holes {
                    for edge in BoundaryEdgeKey.edges(of: ring) where prefectureOwners[edge] != nil {
                        prefectureOwners[edge]?.insert(area.prefectureCode)
                    }
                }
            }
        }
        var frameOwners: [BoundaryEdgeKey: Set<String>] = [:]
        var tokyoPrefectureEdges: Set<BoundaryEdgeKey> = []
        for frame in frames {
            try checkCancellation()
            for polygon in frame.polygons {
                for ring in [polygon.exterior] + polygon.holes {
                    for edge in BoundaryEdgeKey.edges(of: ring) {
                        if prefectureOwners[edge] == nil {
                            frameOwners[edge, default: []].insert(frame.code)
                        } else if frame.code == TokyoSpecialWards.key {
                            tokyoPrefectureEdges.insert(edge)
                        }
                    }
                }
            }
        }
        prefectureEdgeOwners = prefectureOwners
        frameEdgeOwners = frameOwners
        tokyoSpecialWardsPrefectureEdges = tokyoPrefectureEdges
    }

    /// 県境・海岸線1本を、面する都道府県が変わるところで切り分ける。完全制覇した県の県境だけ色を変えるため
    /// (面する県が分からない辺は空の集合)。23区の外周に乗る辺は、ラベルに`TokyoSpecialWards.key`も入れて別の区間にする
    /// (23区の外周を描いているときに省くため)。
    func prefectureChains(of line: BoundaryLine) -> [BoundaryChain] {
        BoundaryChain.split(line.coordinates) { edge in
            let owners = prefectureEdgeOwners[edge] ?? []
            return tokyoSpecialWardsPrefectureEdges.contains(edge) ? owners.union([TokyoSpecialWards.key]) : owners
        }
    }

    /// 23区・政令指定都市の外周を、県境・海岸線と重なる辺を除いて切り分ける。ラベルは辺を外周に持つ枠のキー。
    /// 隣り合う2つの市の境は、キーの小さい方の市だけが返す(同じ辺を2回描かないため。どちらの色で描くかは描く側で決める)。
    /// 23区だけは県境・海岸線に乗る辺も除かず、ラベルに`prefectureLineLabel`を足した区間として返す(1.8.0 (30))。
    func frameChains(of frame: AdministrativeBoundary) -> [BoundaryRingChain] {
        ringChains(of: frame.polygons) { edge in
            if frame.code == TokyoSpecialWards.key, tokyoSpecialWardsPrefectureEdges.contains(edge) {
                return [frame.code, Self.prefectureLineLabel]
            }
            guard let owners = frameEdgeOwners[edge], owners.min() == frame.code else { return nil }
            return owners
        }
    }

    /// 網目の線(県内の市区町村どうしの境)から、23区・政令指定都市の外周と重なる辺を除いた区間。
    /// 除いた辺は外周の線(`frameChains`)が、枠を描かないときは網目と同じ見た目で引き受ける。
    func meshChains(of line: BoundaryLine) -> [BoundaryChain] {
        BoundaryChain.split(line.coordinates) { edge in frameEdgeOwners[edge] == nil ? [] : nil }
    }

    /// 市区町村のピース1枚の線を、県境・海岸線と重なる辺を除き、23区・政令指定都市の外周に乗る辺かどうかで切り分ける。
    /// ラベルはその辺を外周に持つ枠のキー(どの枠にも乗らなければ空)。描く側は、ラベルの枠を描いている区間を省く。
    /// 県境にも枠にも乗らないピース(県の内側で、どの市の外周にも面さない区など)はnil。そのまま縁取りで描けばよい。
    func pieceChains(of polygon: BoundaryPolygon) -> [BoundaryRingChain]? {
        let rings = [polygon.exterior] + polygon.holes
        let touchesHigherLine = rings.contains { ring in
            BoundaryEdgeKey.edges(of: ring).contains { prefectureEdgeOwners[$0] != nil || frameEdgeOwners[$0] != nil }
        }
        guard touchesHigherLine else { return nil }
        return ringChains(of: [polygon]) { edge in
            prefectureEdgeOwners[edge] != nil ? nil : (frameEdgeOwners[edge] ?? [])
        }
    }

    private func ringChains(
        of polygons: [BoundaryPolygon], label: (BoundaryEdgeKey) -> Set<String>?
    ) -> [BoundaryRingChain] {
        var result: [BoundaryRingChain] = []
        for (polygonIndex, polygon) in polygons.enumerated() {
            for (ringIndex, ring) in ([polygon.exterior] + polygon.holes).enumerated() {
                for chain in BoundaryChain.split(ring, label: label) {
                    result.append(BoundaryRingChain(polygonIndex: polygonIndex, ringIndex: ringIndex, chain: chain))
                }
            }
        }
        return result
    }
}

/// 線の一区間。元の線の頂点の番号(`startIndex`〜`endIndex`)と、区間の辺に共通するラベルを持つ。
nonisolated struct BoundaryChain: Equatable, Sendable {
    let coordinates: [CLLocationCoordinate2D]
    let label: Set<String>
    /// 元の線での最初と最後の頂点の番号。地図のidに使う(同じ線から同じ区間を切り出せば同じidになり、作り直さずに済む)。
    /// 輪の継ぎ目をまたいでつないだ区間は`startIndex > endIndex`になる。
    let startIndex: Int
    let endIndex: Int

    /// 線の各辺にラベルを付け、同じラベルの辺が続く区間ごとに切り出す。ラベルがnilの辺は捨てる(描かない)。
    /// 閉じた線(輪)で、最初と最後の区間が同じラベルなら、継ぎ目をまたいで1つにつなぐ。
    static func split(_ line: [CLLocationCoordinate2D], label: (BoundaryEdgeKey) -> Set<String>?) -> [BoundaryChain] {
        guard line.count >= 2 else { return [] }
        // 区間を辺の番号の範囲で集める(辺iは頂点iとi+1を結ぶ)。
        var runs: [(first: Int, last: Int, label: Set<String>)] = []
        for index in 0..<(line.count - 1) {
            let start = BoundaryVertexKey(line[index])
            let end = BoundaryVertexKey(line[index + 1])
            let edgeLabel: Set<String>?
            if start == end {
                // 長さ0の辺は、直前の区間の続きとして扱う(ラベルを持たないため)。
                edgeLabel = runs.last.flatMap { $0.last == index - 1 ? $0.label : nil }
            } else {
                edgeLabel = label(BoundaryEdgeKey(start, end))
            }
            guard let edgeLabel else { continue }
            if let last = runs.last, last.last == index - 1, last.label == edgeLabel {
                runs[runs.count - 1].last = index
            } else {
                runs.append((index, index, edgeLabel))
            }
        }
        let lastEdge = line.count - 2
        let isClosed = BoundaryVertexKey(line[0]) == BoundaryVertexKey(line[line.count - 1])
        if isClosed, runs.count >= 2, let first = runs.first, let last = runs.last,
           first.first == 0, last.last == lastEdge, first.label == last.label {
            // 継ぎ目(最後の頂点=最初の頂点)をまたいでつなぐ。
            let joined = BoundaryChain(
                coordinates: Array(line[last.first...]) + Array(line[1...(first.last + 1)]),
                label: first.label, startIndex: last.first, endIndex: first.last + 1
            )
            return [joined] + runs.dropFirst().dropLast().map { chain(of: $0, in: line) }
        }
        return runs.map { chain(of: $0, in: line) }
    }

    private static func chain(of run: (first: Int, last: Int, label: Set<String>), in line: [CLLocationCoordinate2D]) -> BoundaryChain {
        BoundaryChain(
            coordinates: Array(line[run.first...(run.last + 1)]), label: run.label, startIndex: run.first, endIndex: run.last + 1
        )
    }

    static func == (lhs: BoundaryChain, rhs: BoundaryChain) -> Bool {
        lhs.label == rhs.label && lhs.startIndex == rhs.startIndex && lhs.endIndex == rhs.endIndex
            && lhs.coordinates.map(BoundaryVertexKey.init) == rhs.coordinates.map(BoundaryVertexKey.init)
    }

    /// 地図のidに付ける区間の名前。ラベルも含める(同じ区間でも持ち主が変われば別の線として描き直すため)。
    var idSuffix: String {
        "\(startIndex)-\(endIndex)/\(label.sorted().joined(separator: "+"))"
    }
}

/// ポリゴン(島)の番号と輪(0が外周、1以降が穴)の番号つきの区間。
nonisolated struct BoundaryRingChain: Equatable, Sendable {
    let polygonIndex: Int
    let ringIndex: Int
    let chain: BoundaryChain

    var idSuffix: String {
        "\(polygonIndex)/\(ringIndex)/\(chain.idSuffix)"
    }
}

/// 頂点を完全一致で比べるためのキー(`CLLocationCoordinate2D`はHashableでないため)。
nonisolated struct BoundaryVertexKey: Hashable, Sendable {
    let latitude: Double
    let longitude: Double

    init(_ coordinate: CLLocationCoordinate2D) {
        latitude = coordinate.latitude
        longitude = coordinate.longitude
    }
}

/// 向きを無視した辺。
nonisolated struct BoundaryEdgeKey: Hashable, Sendable {
    let a: BoundaryVertexKey
    let b: BoundaryVertexKey

    init(_ first: BoundaryVertexKey, _ second: BoundaryVertexKey) {
        if (first.latitude, first.longitude) < (second.latitude, second.longitude) {
            a = first
            b = second
        } else {
            a = second
            b = first
        }
    }

    /// 線の辺(長さ0の辺を除く)。
    static func edges(of line: [CLLocationCoordinate2D]) -> [BoundaryEdgeKey] {
        zip(line, line.dropFirst()).compactMap { start, end in
            let from = BoundaryVertexKey(start)
            let to = BoundaryVertexKey(end)
            return from == to ? nil : BoundaryEdgeKey(from, to)
        }
    }
}
