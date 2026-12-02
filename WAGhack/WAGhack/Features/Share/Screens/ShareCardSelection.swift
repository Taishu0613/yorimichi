import Foundation

/// シェア画面で選んでいるカードの中身(範囲・種類・塗り)。描き直しのきっかけにも使う(1.8.0 (7))。
///
/// 写真・箱の見た目・箱の位置・縦長/正方形のような「見た目」は`ShareCardModel`で持ち、ここには「何を描くか」だけを持つ。
struct ShareCardSelection: Hashable {
    var target: ShareCardTarget
    /// この街のカードの種類(`target == .town`のときだけ使う)。
    var townKind: MunicipalityShareKind
    /// テキスト内容「スポット」で載せるスポット(マスタの1件か、カスタム、1.8.0 (18))。
    var spot: ShareCardSpotChoice
    /// 全国の地図の塗り。
    var fill: ShareCardFill
    /// 都道府県のカードの種類(県の制覇率 / 旅の写真の県のカード)。
    var prefectureFocus: PrefectureShareFocus

    /// 都道府県を旅の写真の県のカード(全国の都道府県を数え、地図はその県の外形だけ)で見せるか。
    var isPrefectureArrival: Bool {
        if case .region(.prefecture) = target { return prefectureFocus == .arrival }
        return false
    }

    /// 形を差し替えるのに使う「ポリゴン内容」(`ShareCardSubjectFactory.locationShape`)。
    /// - 街: 選んだもの。
    /// - 都道府県・政令指定都市: 写真が無いカードだけ、(6)の見た目のまま見出しに日本の中の位置を添える(`location`)。
    ///   写真・動画を敷いたカードには添えない(シェア画面で選べないものを出さないため)。
    /// - 全国: もともと日本地図なので添えない。県のカード: 県の外形だけを見せるので添えない(1.8.0 (18))。
    func shapePlace(chosen: ShareCardShapeMode, hasBackground: Bool) -> ShareCardShapeMode {
        switch target {
        case .town: chosen
        case .region(.japan): .shapeOnly
        case .region(.prefecture): isPrefectureArrival || hasBackground ? .shapeOnly : .location
        case .region(.designatedCity): hasBackground ? .shapeOnly : .location
        }
    }

    /// 写真が無いときに本物の地図を敷く、地図の枠の種類(`ShareCardSubject.mapBoxKind`と同じ)。
    var mapBoxKind: ShareCardMapBoxKind {
        switch target {
        case .town: townKind == .firstVisit ? .firstVisit : .trivia
        case .region(.japan): .japan
        case .region: .region
        }
    }

    /// 読み込む地図の範囲。県のカードも県の地図を使う(1.8.0 (18)。(17)までは日本地図)。この街のカードはnil。
    var mapScope: ShareScope? {
        guard case .region(let scope) = target else { return nil }
        return scope
    }
}

/// 選んだもの(`ShareCardSelection`)から、カードの中身と本物の地図の撮り方を決める。
///
/// シェア画面の状態(読み込んだ地図・読み込みを終えた範囲)を受け取るだけで、自分では状態を持たない。
/// 地図のカードと街のカードの描き分けをここに集め、シェア画面には並べ方と操作だけを残す。
struct ShareCardSubjectFactory {
    let store: SilhouetteMapStore
    /// 市区町村から開いたときのその街。
    let townSubject: MunicipalityShareSubject?
    /// 地図の読み込みを終えた範囲(失敗した範囲も含む)。
    let loadedScopes: Set<ShareScope>
    let isTownMapLoaded: Bool

    /// 描いてよいか。地図ができたか、読み込みを終えた(失敗した)範囲なら描く。
    /// 地図の有無も見るのは、同じ地図を別の画面が読み込み中だとシェア画面の読み込みがすぐ戻り、終わりを待てないため。
    func isMapReady(for selection: ShareCardSelection) -> Bool {
        guard let scope = selection.mapScope else {
            return isTownMapLoaded || townSubject.flatMap { $0.target.map(in: store) } != nil
        }
        if loadedScopes.contains(scope) { return true }
        switch scope {
        case .japan: return store.shareCardMaps != nil
        case .prefecture(let code): return store.sharePrefectureMaps[code] != nil
        case .designatedCity(let code): return store.shareDesignatedCityMaps[code] != nil
        }
    }

    /// 本物の地図を重ねるシルエット。全国は2種類の地図が同じ枠なので、市区町村の地図で範囲を決める。
    func silhouetteMap(for selection: ShareCardSelection) -> SilhouetteMap? {
        switch selection.target {
        case .town: townSubject?.target.map(in: store)
        case .region(.japan): store.shareCardMaps?.municipalityMap
        case .region(.prefecture(let code)): store.sharePrefectureMaps[code]
        case .region(.designatedCity(let code)): store.shareDesignatedCityMaps[code]
        }
    }

    /// 「ポリゴン内容」で差し替える形(1.8.0 (8)、(15)で街は3択)。市区町村だけ・一回り大きな地図がまだ無いときはnil。
    ///
    /// - この街: その県の地図で、県の中の位置か県の外形。区なら市(23区)の地図で市の中の位置も
    ///   (`ShareMunicipalityTarget.locationShape(for:showsMunicipalityLines:in:)`)。
    ///   `showsMunicipalityLines`は県の中の位置で、ほかの市区町村の線を描くか(1.8.0 (19)、初期値オフ)。
    /// - 都道府県・政令指定都市: 日本地図(区画=都道府県)を薄く描き、その県を塗る。小さく描くので、進捗の隣の日本地図(`japanMap`)で足りる。
    func locationShape(
        for selection: ShareCardSelection, place: ShareCardShapeMode, showsMunicipalityLines: Bool = false
    ) -> ShareCardShape? {
        guard place.usesSurroundingMap else { return nil }
        switch selection.target {
        case .town:
            return townSubject?.target.locationShape(for: place, showsMunicipalityLines: showsMunicipalityLines, in: store)
        case .region(let scope):
            guard let map = store.japanMap, let prefectureCode = scope.prefectureCodeForLocation else { return nil }
            return ShareCardShape(
                map: map, filledCodes: [prefectureCode], outlineWidth: 0.5, placeholderSystemImage: "map.fill", isLocation: true
            )
        }
    }

    /// 「ポリゴン内容」に使う地図(街は県の地図か、市の中の位置なら市・23区の地図。都道府県・政令指定都市は日本地図)を用意する。
    func loadLocationMap(for selection: ShareCardSelection, place: ShareCardShapeMode) async {
        switch selection.target {
        case .town: await townSubject?.target.loadLocationMap(for: place, in: store)
        case .region: await store.loadJapanMapIfNeeded()
        }
    }

    /// 本物の地図は範囲とカードの地図の枠(形・種類で変わる。`ShareCardMapBox.box(for:size:)`)ごとに撮る。
    /// 豆知識は見出しの下の枠、初訪問はカード全体に敷く。
    func backdropKey(for selection: ShareCardSelection, size: ShareCardSize) -> ShareMapSnapshotStore.Key? {
        let box = ShareCardMapBox.box(for: selection.mapBoxKind, size: size)
        switch selection.target {
        case .town:
            guard let townSubject else { return nil }
            return ShareMapSnapshotStore.Key(id: townSubject.target.snapshotID, box: box)
        case .region(.japan):
            return ShareMapSnapshotStore.Key(id: "japan", box: box)
        case .region(.prefecture(let code)):
            return ShareMapSnapshotStore.Key(id: "prefecture-\(code)", box: box)
        case .region(.designatedCity(let code)):
            return ShareMapSnapshotStore.Key(id: "city-\(code)", box: box)
        }
    }

    /// カードの中身。まだ描けない(地図の読み込み中など)ときはnil。
    ///
    /// - この街: 写真があれば地図を待たずに描く。写真が無いときは形を読み込み終えてから描く(読み込めなければアイコンだけのカード)。
    /// - 全国: 地図を読み込めないとカードの主役が無くなるので、地図ができるまでは描かない(1.8.0 (1)と同じ)。
    /// - 都道府県・政令指定都市: 読み込みを終えたら、地図が無くても数字だけのカードを描く。
    /// - Parameters:
    ///   - infoLine: 初訪問のカードの箱に載せる情報(1.8.0 (12))。ほかのカードでは使わない。
    ///   - customSpot: スポットの「カスタム」で書いたスポット名と説明(1.8.0 (18))。カスタムを選んだときだけ使う。
    ///   - showsSpotDetail: スポットの「説明を表示」(1.8.0 (19))。falseならスポット名だけを載せる。スポットのときだけ使う。
    func subject(
        for selection: ShareCardSelection, summary: ExplorationSummary, hasPhoto: Bool, date: Date = .now,
        infoLine: ShareCardInfoLine = .defaultLine, customSpot: ShareCardCustomSpot = ShareCardCustomSpot(name: "", detail: ""),
        showsSpotDetail: Bool = true
    ) -> ShareCardSubject? {
        switch selection.target {
        case .town:
            return townSubject(
                for: selection, summary: summary, hasPhoto: hasPhoto, date: date, infoLine: infoLine, customSpot: customSpot,
                showsSpotDetail: showsSpotDetail
            )
        case .region(let scope):
            guard isMapReady(for: selection) else { return nil }
            switch scope {
            case .japan:
                guard let maps = store.shareCardMaps else { return nil }
                return .japan(ShareCardContent(summary: summary, date: date), fill: selection.fill, maps: maps)
            case .prefecture(let code):
                guard let prefecture = summary.prefectures.first(where: { $0.code == code }) else { return nil }
                let map = store.sharePrefectureMaps[code]
                if selection.isPrefectureArrival {
                    // 県のカードは県全体を塗る(1.8.0 (18))。
                    let areaCodes = map.map { Set($0.areas.map(\.code)) } ?? []
                    return .region(
                        RegionShareCardContent(arrival: prefecture, summary: summary, areaCodes: areaCodes, date: date), map: map
                    )
                }
                return .region(RegionShareCardContent(prefecture: prefecture, date: date), map: map)
            case .designatedCity(let code):
                guard let city = summary.designatedCities.first(where: { $0.code == code }) else { return nil }
                return .region(RegionShareCardContent(city: city, date: date), map: store.shareDesignatedCityMaps[code])
            }
        }
    }

    private func townSubject(
        for selection: ShareCardSelection, summary: ExplorationSummary, hasPhoto: Bool, date: Date, infoLine: ShareCardInfoLine,
        customSpot: ShareCardCustomSpot, showsSpotDetail: Bool
    ) -> ShareCardSubject? {
        // 入口は`canShare`のときだけ出すので、出せる種類が無いことは無い。万一のときは何も描かない。
        guard let townSubject, hasPhoto || isMapReady(for: selection), townSubject.availableKinds.contains(selection.townKind) else {
            return nil
        }
        let townTarget = townSubject.target
        let map = townTarget.map(in: store)
        let highlightedCodes = map.map(townTarget.highlightedCodes(in:)) ?? []
        if selection.townKind == .firstVisit {
            let prefectureCode = String(townTarget.code.prefix(2))
            let content = FirstVisitShareCardContent(
                municipalityName: townTarget.name, prefectureName: townTarget.prefectureName, progress: summary.progress,
                firstVisitDate: townSubject.firstVisitDate,
                prefectureProgress: summary.prefectures.first { $0.code == prefectureCode }?.progress,
                shareDate: date, infoLine: infoLine
            )
            return .firstVisit(content, map: map, highlightedCodes: highlightedCodes)
        }
        guard let topic = townSubject.topic(
            for: selection.townKind, spot: selection.spot, customSpot: customSpot, showsSpotDetail: showsSpotDetail
        ) else { return nil }
        let content = TriviaShareCardContent(
            municipalityName: townTarget.name, prefectureName: townTarget.prefectureName, topic: topic
        )
        return .trivia(content, map: map, highlightedCodes: highlightedCodes)
    }
}

private extension ShareScope {
    /// 「日本の中の位置」で塗る都道府県。政令指定都市はその市のある県。
    var prefectureCodeForLocation: String? {
        switch self {
        case .japan: nil
        case .prefecture(let code): code
        case .designatedCity(let code): String(code.prefix(2))
        }
    }
}
