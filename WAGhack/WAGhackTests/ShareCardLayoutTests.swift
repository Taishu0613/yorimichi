import CoreGraphics
import Foundation
import SwiftUI
import Testing
import UIKit
@testable import WAGhack

/// カードの箱の見た目・大きさ・アプリ名の角・添える形・形の見せ方(1.8.0 (9)で(6)の箱に戻し、(10)で2つの大きさにした)、
/// ポリゴンの3種・タップで寄せる7つの位置・ドラッグの吸い付き・シェアする内容の3つ(1.8.0 (11))、
/// 都道府県の「全国の都道府県」・図鑑の入口の縮め方(1.8.0 (7))。
@MainActor
struct ShareCardLayoutTests {
    // MARK: - 箱

    /// 1.8.0 (14)で縦書き・線の地図を足した。標準・小さい箱は(10)の「箱の大きさ」と同じキー・値で前の選択を引き継ぐ。
    @Test func レイアウトは標準_小さい箱_縦書き_線の地図で初めは標準() {
        #expect(ShareCardArrangement.defaultArrangement == .standard)
        #expect(ShareCardArrangement.storageKey == "shareCardBoxSize")
        #expect(ShareCardArrangement.allCases.map(\.rawValue) == ["standard", "compact", "vertical", "lineMap"])
        #expect(ShareCardArrangement.allCases.map(\.title) == ["標準", "小さい箱", "縦書き", "線の地図"])
        #expect(ShareCardArrangement.allCases.filter(\.usesBox) == [.standard, .compact])
        #expect(ShareCardPosition.initial(for: .vertical).placement == .topTrailing)
        #expect(ShareCardPosition.initial(for: .lineMap).placement == .bottom)
        #expect(Set([
            ShareCardArrangement.storageKey, ShareCardBoxStyle.storageKey, ShareCardShapeMode.storageKey, ShareCardPolygonStyle.storageKey,
            ShareCardTypeface.storageKey, ShareCardStacking.storageKey, ShareCardShapeMode.showsMunicipalityLinesStorageKey,
            ShareCardSpotChoice.showsDetailStorageKey,
        ]).count == 8)
        #expect(ShareCardModel(subject: .trivia(trivia(.highlights("城がある。")), map: nil, highlightedCodes: []), size: .story).position == .initial)
    }

    /// 1.8.0 (17): ポリゴン「大きく」のときの並び。初めは(16)までと同じ上下。
    @Test func 並びは上下_左右_重ねるで初めは上下() {
        #expect(ShareCardStacking.defaultStacking == .stacked)
        #expect(ShareCardStacking.allCases.map(\.rawValue) == ["stacked", "sideBySide", "overlaid"])
        #expect(ShareCardStacking.allCases.map(\.title) == ["上下", "左右", "重ねる"])
        #expect(ShareCardModel(subject: .trivia(trivia(.highlights("城がある。")), map: nil, highlightedCodes: []), size: .story).stacking == .stacked)
    }

    // MARK: - 県の線画の政令指定都市とピン(1.8.0 (17))

    /// 県の線画では政令指定都市を1つの市で描き、選んだ街がその市の区なら、その市だけ区に分けて描く。
    @Test func 県の線画は政令指定都市を市で描き選んだ区の市だけ区に分ける() {
        let nagoya = DesignatedCity.key(prefectureCode: "23", cityName: "名古屋市")
        let toyota = "23211"
        let map = SilhouetteMap(
            areas: [nagoya, "23101", "23106", toyota].map { SilhouetteMap.Area(code: $0, rings: []) }, aspectRatio: 1, insetFrame: nil
        )
        let locationMap = ShareLocationPrefectureMap(map: map, cityKeyByWardCode: ["23101": nagoya, "23106": nagoya])
        #expect(locationMap.map(showingWardsOf: nil).areas.map(\.code) == [nagoya, toyota])
        #expect(locationMap.map(showingWardsOf: nagoya).areas.map(\.code) == ["23101", "23106", toyota])

        let ward = ShareMunicipalityTarget(code: "23106", name: "名古屋市中区", prefectureName: "愛知県")
        #expect(ward.wardCityKey == nagoya)
        #expect(ward.locationAreaCode == "23106")
        let city = ShareMunicipalityTarget(code: "23100", name: "名古屋市", prefectureName: "愛知県", wardCodes: ["23101", "23106"])
        #expect(city.wardCityKey == nil)
        #expect(city.locationAreaCode == nagoya)
        // 東京都の特別区は政令指定都市の区ではない。
        #expect(ShareMunicipalityTarget(code: "13101", name: "千代田区", prefectureName: "東京都").wardCityKey == nil)
    }

    @Test func ピンは塗る区画のいちばん大きい輪の重心に立てる() throws {
        let large = [CGPoint(x: 0, y: 0), CGPoint(x: 0.4, y: 0), CGPoint(x: 0.4, y: 0.4), CGPoint(x: 0, y: 0.4), CGPoint(x: 0, y: 0)]
        let island = [CGPoint(x: 0.9, y: 0.9), CGPoint(x: 1, y: 0.9), CGPoint(x: 1, y: 1), CGPoint(x: 0.9, y: 0.9)]
        let map = SilhouetteMap(
            areas: [SilhouetteMap.Area(code: "a", rings: [large, island]), SilhouetteMap.Area(code: "b", rings: [])], aspectRatio: 1, insetFrame: nil
        )
        let pin = try #require(map.centroid(of: ["a"]))
        #expect(abs(pin.x - 0.2) < 0.0001)
        #expect(abs(pin.y - 0.2) < 0.0001)
        #expect(map.centroid(of: ["b"]) == nil)
    }

    /// 選んだ値はUserDefaultsに`rawValue`で残る。(5)(6)と同じキー・値にして、前に選んだ見た目を引き継ぐ。
    @Test func 箱の見た目と形の見せ方の初めの値と覚えておく値() {
        #expect(ShareCardBoxStyle.defaultStyle == .app)
        #expect(ShareCardBoxStyle.storageKey == "shareCardBoxStyle")
        #expect(ShareCardBoxStyle.allCases.map(\.rawValue) == ["app", "whiteLine", "blackLine"])
        #expect(ShareCardBoxStyle.allCases.map(\.title) == ["アプリの色", "白の線", "黒の線"])
        // 1.8.0 (15)で「都道府県だけ」を足して3択に。(8)からの値はそのまま引き継ぐ。
        #expect(ShareCardShapeMode.defaultMode == .location)
        // (22)で区だけの「市の中の位置」を足した(並びは狭い範囲から広い範囲へ)。
        #expect(ShareCardShapeMode.allCases.map(\.rawValue) == ["shapeOnly", "cityLocation", "location", "prefectureOnly"])
        #expect(ShareCardShapeMode.allCases.map(\.title) == ["市区町村だけ", "市の中の位置", "県の中の位置", "都道府県だけ"])
        #expect(ShareCardShapeMode.allCases.filter(\.usesSurroundingMap) == [.cityLocation, .location, .prefectureOnly])
        #expect(ShareCardShapeMode.allCases.filter(\.showsPosition) == [.cityLocation, .location])
        #expect(ShareCardBoxStyle.storageKey != ShareCardShapeMode.storageKey)
    }

    /// 1.8.0 (22): 「市の中の位置」は政令指定都市の区と東京23区だけに出す。23区では「23区内の位置」と呼ぶ。
    /// 区でない街・政令指定都市そのものには出さず、覚えている値が市の中の位置でも県の中の位置で描く。
    @Test func 市の中の位置は政令市の区と23区だけに出す() {
        let naka = ShareMunicipalityTarget(code: "23106", name: "名古屋市中区", prefectureName: "愛知県")
        #expect(naka.shapeModeOptions == [.shapeOnly, .cityLocation, .location, .prefectureOnly])
        #expect(naka.shapeModeOptions.map(naka.title(of:)) == ["市区町村だけ", "市の中の位置", "県の中の位置", "都道府県だけ"])
        #expect(naka.wardGroup == .designatedCity(prefectureCode: "23", cityName: "名古屋市"))
        #expect(naka.availableShapeMode(.cityLocation) == .cityLocation)

        let shibuya = ShareMunicipalityTarget(code: "13113", name: "渋谷区", prefectureName: "東京都")
        #expect(shibuya.shapeModeOptions.map(shibuya.title(of:)) == ["市区町村だけ", "23区内の位置", "県の中の位置", "都道府県だけ"])
        #expect(shibuya.wardGroup == .tokyoSpecialWards)

        let iwakura = ShareMunicipalityTarget(code: "23228", name: "岩倉市", prefectureName: "愛知県")
        let nagoya = ShareMunicipalityTarget(code: "23100", name: "名古屋市", prefectureName: "愛知県", wardCodes: ["23101", "23106"])
        let hachioji = ShareMunicipalityTarget(code: "13201", name: "八王子市", prefectureName: "東京都")
        for town in [iwakura, nagoya, hachioji] {
            #expect(town.wardGroup == nil)
            #expect(town.shapeModeOptions == [.shapeOnly, .location, .prefectureOnly])
            #expect(town.availableShapeMode(.cityLocation) == .location)
            #expect(town.availableShapeMode(.prefectureOnly) == .prefectureOnly)
        }
    }

    /// 1.8.0 (13): 書体。初めはゴシック((12)までの見た目)。写真が無いカードはいつもゴシックで描く。
    /// 枠線は(19)で選択肢を消し、写真・動画を敷いたカードはいつも「なし」、写真が無いカードは(6)の見た目のまま「あり」。
    @Test func 書体の初めの値と枠線は写真を敷けばいつもなし() {
        #expect(ShareCardTypeface.defaultTypeface == .gothic)
        #expect(ShareCardTypeface.allCases.map(\.rawValue) == ["gothic", "mincho"])
        #expect(ShareCardTypeface.allCases.map(\.title) == ["ゴシック", "明朝"])
        #expect((0.8...0.85).contains(ShareCardTypeface.condensedWidthRatio))

        let card = ShareCardSubject.trivia(trivia(.highlights("城がある。")), map: nil, highlightedCodes: [])
        var model = ShareCardModel(subject: card, size: .story, typeface: .mincho)
        #expect(model.effectiveTypeface == .gothic)
        #expect(model.effectiveBorder == .shown)
        model.photo = UIImage()
        #expect(model.effectiveTypeface == .mincho)
        #expect(model.effectiveBorder == .hidden)
        // (18)までに「あり」を保存していても読まない。
        UserDefaults.standard.set("shown", forKey: "shareCardBorder")
        defer { UserDefaults.standard.removeObject(forKey: "shareCardBorder") }
        #expect(ShareCardModel(subject: card, size: .story, isVideoSticker: true).effectiveBorder == .hidden)
    }

    /// 1.8.0 (19): 「県の中の位置」の市区町村の線は初めはオフ。スポットの「説明を表示」は初めはオン(シェア画面の`@AppStorage`の初めの値)。
    @Test func 市区町村の線のキーと説明を表示のキー() {
        #expect(ShareCardShapeMode.showsMunicipalityLinesStorageKey == "shareCardShowsMunicipalityLines")
        #expect(ShareCardSpotChoice.showsDetailStorageKey == "shareCardShowsSpotDetail")
    }

    @Test func 写真が無いときは箱をアプリの色で描く() {
        let card = ShareCardSubject.trivia(trivia(.highlights("城がある。")), map: nil, highlightedCodes: [])
        var model = ShareCardModel(subject: card, size: .story, boxStyle: .whiteLine)
        #expect(model.effectiveBoxStyle == .app)
        model.photo = UIImage()
        #expect(model.effectiveBoxStyle == .whiteLine)
    }

    @Test func 写真を敷いた街のカードは上に大きな形を描くので名前には形を添えない() {
        let photo = UIImage()
        let location = ShareCardShape(map: nil, filledCodes: ["23100"], outlineWidth: 0.5, placeholderSystemImage: "map.fill", isLocation: true)
        let firstVisitCard = ShareCardSubject.firstVisit(firstVisit(date: nil), map: nil, highlightedCodes: [])
        let triviaCard = ShareCardSubject.trivia(trivia(.highlights("城がある。")), map: nil, highlightedCodes: [])
        #expect(ShareCardModel(subject: firstVisitCard, size: .story, photo: photo, locationShape: location).boxShape == nil)
        #expect(ShareCardModel(subject: triviaCard, size: .story, photo: photo).boxShape == nil)
        // 大きく描く形は、県の中の位置を選んでいればその形、形だけならその街の形。
        #expect(ShareCardModel(subject: triviaCard, size: .story, photo: photo, locationShape: location).shape.isLocation)
        #expect(!ShareCardModel(subject: triviaCard, size: .story, photo: photo).shape.isLocation)
        // 写真が無いときは地図の枠に形を大きく描くので、形だけなら添えず、位置なら添える。
        #expect(ShareCardModel(subject: triviaCard, size: .story).boxShape == nil)
        #expect(ShareCardModel(subject: triviaCard, size: .story, locationShape: location).boxShape?.isLocation == true)
    }

    @Test func 箱の中の情報は全国_県内_年月日から選ぶ() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try #require(TimeZone(identifier: "Asia/Tokyo"))
        let firstVisit = try #require(calendar.date(from: DateComponents(year: 2026, month: 11, day: 28, hour: 9)))
        let shareDay = try #require(calendar.date(from: DateComponents(year: 2026, month: 11, day: 29, hour: 9)))
        func content(_ line: ShareCardInfoLine, firstVisitDate: Date? = nil, prefecture: ExplorationCount? = ExplorationCount(visited: 12, total: 54)) -> FirstVisitShareCardContent {
            FirstVisitShareCardContent(
                municipalityName: "名古屋市", prefectureName: "愛知県", progress: ExplorationCount(visited: 124, total: 1_918),
                firstVisitDate: firstVisitDate, prefectureProgress: prefecture, shareDate: shareDay, infoLine: line
            )
        }
        let nationwide = content(.nationwide)
        #expect(nationwide.compactSummaryText(calendar: calendar) == "愛知県 · 全国 \(124.formatted())/\(1_918.formatted()) (\(nationwide.percentageText))")
        // 県内は県名が重なるので頭の県名を省く。「初訪問」は書かない。
        let prefecture = content(.prefecture)
        let aichi = ExplorationCount(visited: 12, total: 54).percentageText
        #expect(prefecture.compactSummaryText(calendar: calendar) == "愛知県 12/54 (\(aichi))")
        #expect(prefecture.info(calendar: calendar) == .count(scope: "愛知県", .init(ExplorationCount(visited: 12, total: 54))))
        // 県内の数が分からなければ全国。
        #expect(content(.prefecture, prefecture: nil).info(calendar: calendar) == nationwide.info(calendar: calendar))
        // 年月日は初めて訪れた日が分かればその日、分からなければシェアする日。
        #expect(content(.date, firstVisitDate: firstVisit).info(calendar: calendar) == .date(text: "2026年11月28日", isFirstVisit: true))
        #expect(content(.date).info(calendar: calendar) == .date(text: "2026年11月29日", isFirstVisit: false))
        #expect(content(.date).compactSummaryText(calendar: calendar) == "愛知県 · 2026年11月29日")
        #expect(ShareCardInfoLine.defaultLine == .prefecture)
    }

    @Test func 位置を選んだときはどのカードにも位置の形を添える() {
        let location = ShareCardShape(map: nil, filledCodes: ["23"], outlineWidth: 0.5, placeholderSystemImage: "map.fill", isLocation: true)
        let summary = makeSummary(visitedCodes: ["23101"])
        let aichi = summary.prefectures.first { $0.code == "23" }!
        let regionCard = ShareCardSubject.region(RegionShareCardContent(prefecture: aichi, date: .now), map: nil)
        #expect(ShareCardModel(subject: regionCard, size: .story, locationShape: location).boxShape?.isLocation == true)
        #expect(ShareCardModel(subject: regionCard, size: .story, photo: UIImage(), locationShape: location).boxShape?.isLocation == true)
        // 形だけの制覇率のカードは、写真の上・地図の枠に塗った地図を大きく描くので添えない。
        #expect(ShareCardModel(subject: regionCard, size: .story, photo: UIImage()).boxShape == nil)
    }

    @Test func 写真が無いときの地図の枠はカードの種類で決まる() {
        #expect(selection(.town, townKind: .firstVisit).mapBoxKind == .firstVisit)
        #expect(selection(.town, townKind: .legend).mapBoxKind == .trivia)
        #expect(selection(.region(.japan)).mapBoxKind == .japan)
        #expect(selection(.region(.prefecture(code: "23")), focus: .arrival).mapBoxKind == .region)
        #expect(ShareCardMapBox.box(for: .firstVisit, size: .story) == .firstVisitStory)
        #expect(ShareCardMapBox.box(for: .trivia, size: .square) == .triviaSquare)
    }

    @Test func 本文の文字は大きい順に試して小さくしすぎない() {
        let scales = TriviaShareCardView.textScales
        #expect(scales.first == 1)
        #expect(scales == scales.sorted(by: >))
        #expect((scales.last ?? 0) >= 0.6)
    }

    /// 1.8.0 (17): 「ポリゴン内容」を選べるのは街から開いた旅の写真だけ(県のカードでも出す)。県・政令市は写真が無いカードだけ(6)のまま日本の中の位置を添える。
    @Test func 場所を選べるのは街から開いた旅の写真だけで県は写真が無いときだけ日本の中の位置() {
        #expect(ShareCardChoice(purpose: .trip).canChoosePolygonContent(hasTown: true))
        #expect(!ShareCardChoice(purpose: .trip).canChoosePolygonContent(hasTown: false))
        #expect(!ShareCardChoice(purpose: .prefectureProgress).canChoosePolygonContent(hasTown: true))
        #expect(!ShareCardChoice(purpose: .japanProgress).canChoosePolygonContent(hasTown: true))

        for mode in ShareCardShapeMode.allCases {
            #expect(selection(.town).shapePlace(chosen: mode, hasBackground: true) == mode)
            #expect(selection(.town).shapePlace(chosen: mode, hasBackground: false) == mode)
            #expect(selection(.region(.prefecture(code: "23"))).shapePlace(chosen: mode, hasBackground: false) == .location)
            #expect(selection(.region(.designatedCity(code: "23100"))).shapePlace(chosen: mode, hasBackground: false) == .location)
            #expect(selection(.region(.prefecture(code: "23"))).shapePlace(chosen: mode, hasBackground: true) == .shapeOnly)
            #expect(selection(.region(.japan)).shapePlace(chosen: mode, hasBackground: false) == .shapeOnly)
            #expect(selection(.region(.prefecture(code: "23")), focus: .arrival).shapePlace(chosen: mode, hasBackground: false) == .shapeOnly)
        }
    }

    @Test func 初めて訪れた日が分かるときだけ日付を載せる() {
        let date = Calendar(identifier: .gregorian).date(from: DateComponents(timeZone: TimeZone(identifier: "Asia/Tokyo"), year: 2026, month: 11, day: 8, hour: 9))!
        #expect(FirstVisitShareCardContent.dateText(for: date, timeZone: TimeZone(identifier: "Asia/Tokyo")!) == "2026.11.08")
        let withDate = ShareCardSubject.firstVisit(firstVisit(date: date), map: nil, highlightedCodes: []).summary
        #expect(withDate.firstVisitDateText?.hasPrefix("初めて訪れた日 2026.11.") == true)
        let withoutDate = ShareCardSubject.firstVisit(firstVisit(date: nil), map: nil, highlightedCodes: []).summary
        #expect(withoutDate.firstVisitDateText == nil)
        #expect(withoutDate.label == "初訪問")
    }

    // MARK: - ポリゴン(1.8.0 (11))

    @Test func ポリゴンは大きく文章の横なしで初めは大きく() {
        #expect(ShareCardPolygonStyle.defaultStyle == .large)
        #expect(ShareCardPolygonStyle.allCases.map(\.rawValue) == ["large", "beside", "none"])
        #expect(ShareCardPolygonStyle.allCases.map(\.title) == ["大きく", "文章の横", "なし"])
    }

    @Test func 文章の横は写真を敷いたときだけ名前の左に形を添える() {
        let photo = UIImage()
        let location = ShareCardShape(map: nil, filledCodes: ["23100"], outlineWidth: 0.5, placeholderSystemImage: "map.fill", isLocation: true)
        let triviaCard = ShareCardSubject.trivia(trivia(.highlights("城がある。")), map: nil, highlightedCodes: [])
        var model = ShareCardModel(subject: triviaCard, size: .story, photo: photo, locationShape: location)
        #expect(model.showsLargePolygon)
        #expect(model.besideShape == nil)
        model.polygonStyle = .beside
        #expect(!model.showsLargePolygon)
        #expect(model.besideShape?.isLocation == true)
        #expect(model.boxShape == nil)
        model.polygonStyle = .none
        #expect(!model.showsLargePolygon)
        #expect(model.besideShape == nil)
        #expect(model.boxShape == nil)
        // 写真が無いときは(6)の並びのまま(ポリゴンの種類は使わない)。
        model.photo = nil
        model.polygonStyle = .beside
        #expect(model.besideShape == nil)
        #expect(model.boxShape?.isLocation == true)
    }

    @Test func 地図のカードはポリゴンが塗った地図で位置は見出しに小さく添える() throws {
        let location = ShareCardShape(map: nil, filledCodes: ["23"], outlineWidth: 0.5, placeholderSystemImage: "map.fill", isLocation: true)
        let aichi = try #require(makeSummary(visitedCodes: ["23101"]).prefectures.first { $0.code == "23" })
        var model = ShareCardModel(
            subject: .region(RegionShareCardContent(prefecture: aichi, date: .now), map: nil), size: .story, photo: UIImage(), locationShape: location
        )
        #expect(model.boxShape?.isLocation == true)
        model.polygonStyle = .beside
        #expect(model.besideShape?.isLocation == false)
        #expect(model.boxShape?.isLocation == true)
        // なしは何も添えない。
        model.polygonStyle = .none
        #expect(model.besideShape == nil)
        #expect(model.boxShape == nil)
    }

    // MARK: - 位置(1.8.0 (11))

    @Test func タップした所をカードの3かける3で7つの位置に分ける() {
        func at(_ x: CGFloat, _ y: CGFloat) -> ShareCardPlacement { .nearest(toUnitPoint: CGPoint(x: x, y: y)) }
        #expect(at(0.1, 0.1) == .topLeading)
        #expect(at(0.5, 0.1) == .top)
        #expect(at(0.9, 0.1) == .topTrailing)
        // 真ん中の段は左右も真ん中。
        #expect(at(0.1, 0.5) == .center)
        #expect(at(0.5, 0.5) == .center)
        #expect(at(0.9, 0.5) == .center)
        #expect(at(0.1, 0.9) == .bottomLeading)
        #expect(at(0.5, 0.9) == .bottom)
        #expect(at(0.9, 0.9) == .bottomTrailing)
        #expect(ShareCardPlacement.defaultPlacement == .bottom)
        #expect(ShareCardPlacement.allCases.filter(\.isCorner).count == 4)
    }

    @Test func 寄せた位置の枠は並べる範囲の端か真ん中() {
        let area = CGRect(x: 10, y: 20, width: 300, height: 500)
        let size = CGSize(width: 100, height: 50)
        #expect(ShareCardPlacement.topLeading.frame(of: size, in: area).origin == CGPoint(x: 10, y: 20))
        #expect(ShareCardPlacement.top.frame(of: size, in: area).origin == CGPoint(x: 110, y: 20))
        #expect(ShareCardPlacement.center.frame(of: size, in: area).origin == CGPoint(x: 110, y: 245))
        #expect(ShareCardPlacement.bottomTrailing.frame(of: size, in: area).origin == CGPoint(x: 210, y: 470))
    }

    @Test func タップで寄せると文字を動かした分は0に戻りポリゴンのずれと大きさは残る() {
        let position = ShareCardPosition(
            placement: .bottom, offset: CGSize(width: 30, height: -40), polygonOffset: CGSize(width: 5, height: 6), polygonScale: 1.2
        )
        #expect(position.placed(at: .topLeading) == ShareCardPosition(
            placement: .topLeading, offset: .zero, polygonOffset: CGSize(width: 5, height: 6), polygonScale: 1.2
        ))
    }

    /// 1.8.0 (17): 箱とポリゴンは別々に動かすので、寄せる位置は変えず、動かしたものの枠だけを7つの位置に吸い付ける。
    @Test func ドラッグを離したとき動かしたものの枠が近い位置に吸い付き遠ければそのまま() {
        let cardSize = ShareCardSize.story.pointSize
        let area = ShareCardInsets.photoContentArea(.story)
        let itemSize = CGSize(width: 200, height: 120)
        let topLeading = ShareCardPlacement.topLeading.frame(of: itemSize, in: area)
        // 左上に寄せたときの位置からカード幅の8%(28.8pt)以内なら左上に吸い付く。
        #expect(ShareCardPosition.snapDelta(for: topLeading.offsetBy(dx: 20, dy: 10), in: area, cardSize: cardSize) == CGSize(width: -20, height: -10))
        // どこからも遠ければ、置いた所のまま。
        let middleLeft = CGRect(x: area.minX + 30, y: area.minY + 130, width: 200, height: 120)
        #expect(ShareCardPosition.snapDelta(for: middleLeft, in: area, cardSize: cardSize) == .zero)
        // 真ん中がカードの外に出たら、外に出ない所まで戻す。
        let outside = CGRect(x: cardSize.width - 50, y: 200, width: 200, height: 120)
        #expect(ShareCardPosition.snapDelta(for: outside, in: area, cardSize: cardSize) == CGSize(width: -50, height: 0))
    }

    @Test func ドラッグ中は真ん中の線に近ければ合わせてガイド線を出す() {
        let cardSize = CGSize(width: 360, height: 640)
        let frame = CGRect(x: 80, y: 400, width: 200, height: 100)
        let aligned = ShareCardPosition.alignedToCenterLines(offset: CGSize(width: 3, height: -127), groupFrameWithoutOffset: frame, cardSize: cardSize)
        #expect(aligned.offset == CGSize(width: 0, height: -130))
        #expect(aligned.guides == ShareCardGuides(vertical: true, horizontal: true))
        let apart = ShareCardPosition.alignedToCenterLines(offset: CGSize(width: 20, height: 0), groupFrameWithoutOffset: frame, cardSize: cardSize)
        #expect(apart.offset == CGSize(width: 20, height: 0))
        #expect(!apart.guides.isVisible)
    }

    @Test func ピンチのポリゴンの大きさは範囲に収める() {
        let position = ShareCardPosition()
        #expect(position.scaled(by: 10, from: 1).polygonScale == ShareCardPosition.polygonScaleRange.upperBound)
        #expect(position.scaled(by: 0.1, from: 1).polygonScale == ShareCardPosition.polygonScaleRange.lowerBound)
        #expect(abs(position.scaled(by: 1.1, from: 1).polygonScale - 1.1) < 0.0001)
    }

    @Test func アプリ名はふだん右下で重なれば右上それも重なれば左下() {
        for size in ShareCardSize.allCases {
            let frame = { (corner: ShareCardLogoCorner) in ShareCardAppMark.cornerFrame(corner, size: size) }
            let bottom = frame(.bottomTrailing)
            // どれもカードの端から小さな余白だけあけた角。
            #expect(bottom.maxX == size.pointSize.width - ShareCardAppMark.margin(for: size))
            #expect(bottom.maxY == size.pointSize.height - ShareCardAppMark.margin(for: size))
            #expect(frame(.topTrailing).minY == ShareCardAppMark.margin(for: size))
            #expect(frame(.bottomLeading).minX == ShareCardAppMark.margin(for: size))
            // 下に寄せた箱(並べる範囲の下端まで)は、右下のアプリ名に掛からない。
            let area = ShareCardInsets.photoContentArea(size)
            let box = CGRect(x: area.minX, y: area.maxY - 120, width: area.width, height: 120)
            #expect(ShareCardLogoCorner.corner(avoiding: box, logoFrame: frame) == .bottomTrailing)
            // 右下の角まで下げて重なったら右上。
            #expect(ShareCardLogoCorner.corner(avoiding: box.offsetBy(dx: 0, dy: 80), logoFrame: frame) == .topTrailing)
            // 右側の縦いっぱいに重なったら左下。
            let tall = CGRect(x: size.pointSize.width / 2, y: 0, width: size.pointSize.width / 2, height: size.pointSize.height)
            #expect(ShareCardLogoCorner.corner(avoiding: tall, logoFrame: frame) == .bottomLeading)
        }
        #expect(ShareCardLogoCorner.corner(avoiding: nil, logoFrame: { _ in .zero }) == .bottomTrailing)
    }

    // MARK: - シェアする内容(1.8.0 (11))

    @Test func シェアする内容は旅の写真と県と全国の制覇率() {
        #expect(ShareCardPurpose.allCases.map(\.title) == ["旅の写真", "県の制覇率", "全国の制覇率"])
        #expect(ShareCardPurpose.available(hasTown: true, hasPrefectures: true, hasDesignatedCities: false) == [.trip, .prefectureProgress, .japanProgress])
        // まだどこも訪れていなければ全国だけ(街から開いたら旅の写真も)。
        #expect(ShareCardPurpose.available(hasTown: false, hasPrefectures: false, hasDesignatedCities: false) == [.japanProgress])
        #expect(ShareCardPurpose.available(hasTown: true, hasPrefectures: false, hasDesignatedCities: false) == [.trip, .japanProgress])
        #expect(MunicipalityShareKind.allCases.map(\.textTitle) == ["なし", "みどころ", "都市伝説", "スポット"])
    }

    @Test func 開いた場所で初めの内容を決める() {
        let subject = MunicipalityShareSubject(
            target: ShareMunicipalityTarget(code: "23100", name: "名古屋市", prefectureName: "愛知県"),
            isVisited: true, highlightsText: "城がある。", legendText: "", spots: []
        )
        #expect(ShareCardPurpose.initial(for: .town(subject, initialKind: nil)) == .trip)
        #expect(ShareCardPurpose.initial(for: .region(.japan)) == .japanProgress)
        #expect(ShareCardPurpose.initial(for: .region(.prefecture(code: "23"))) == .prefectureProgress)
        #expect(ShareCardPurpose.initial(for: .region(.designatedCity(code: "23100"))) == .prefectureProgress)
    }

    /// 1.8.0 (17): 街か県かは「ポリゴン内容」で決める(都道府県だけなら県のカード)。
    @Test func 旅の写真はポリゴン内容で街かその県の来たカード() {
        var choice = ShareCardChoice(purpose: .trip, townKind: .legend)
        for mode in [ShareCardShapeMode.shapeOnly, .location] {
            let town = choice.selection(shapeMode: mode, townPrefectureCode: "23", prefectureCodes: ["13", "23"], designatedCityCodes: [])
            #expect(town.target == .town)
            #expect(town.townKind == .legend)
        }
        let prefecture = choice.selection(shapeMode: .prefectureOnly, townPrefectureCode: "23", prefectureCodes: ["13", "23"], designatedCityCodes: [])
        #expect(prefecture.target == .region(.prefecture(code: "23")))
        #expect(prefecture.isPrefectureArrival)
        // 街から開いていなければ、選んだ県(無ければ候補の先頭)の来たカード。
        #expect(choice.selection(townPrefectureCode: nil, prefectureCodes: ["13", "23"], designatedCityCodes: []).target == .region(.prefecture(code: "13")))
        choice.regionScope = .designatedCity(code: "23100")
        #expect(choice.selection(townPrefectureCode: nil, prefectureCodes: ["13", "23"], designatedCityCodes: ["23100"]).target == .region(.prefecture(code: "23")))
    }

    @Test func 県の制覇率は選んだ県か政令市で無ければ街の県か候補の先頭() {
        var choice = ShareCardChoice(purpose: .prefectureProgress)
        #expect(choice.selection(townPrefectureCode: "23", prefectureCodes: ["13", "23"], designatedCityCodes: []).target == .region(.prefecture(code: "23")))
        #expect(choice.selection(townPrefectureCode: nil, prefectureCodes: ["13", "23"], designatedCityCodes: []).target == .region(.prefecture(code: "13")))
        #expect(choice.selection(townPrefectureCode: nil, prefectureCodes: [], designatedCityCodes: ["23100"]).target == .region(.designatedCity(code: "23100")))
        choice.regionScope = .designatedCity(code: "23100")
        let city = choice.selection(townPrefectureCode: "23", prefectureCodes: ["13", "23"], designatedCityCodes: ["23100"])
        #expect(city.target == .region(.designatedCity(code: "23100")))
        #expect(!city.isPrefectureArrival)
        // 選んだものが候補に無ければ(訪問記録が消えたなど)初めの候補に戻す。
        choice.regionScope = .prefecture(code: "47")
        #expect(choice.selection(townPrefectureCode: nil, prefectureCodes: ["13"], designatedCityCodes: []).target == .region(.prefecture(code: "13")))
        // 全国の制覇率は塗りの単位を引き継ぐ。
        choice.purpose = .japanProgress
        choice.fill = .prefectures
        let japan = choice.selection(townPrefectureCode: nil, prefectureCodes: ["13"], designatedCityCodes: [])
        #expect(japan.target == .region(.japan))
        #expect(japan.fill == .prefectures)
    }

    // MARK: - 旅の写真の県のカード

    /// 1.8.0 (18): 日本地図は出さず、その県の地図だけを使う。
    @Test func 県のカードはその県の地図だけを読み込む() {
        let arrival = selection(.region(.prefecture(code: "23")), focus: .arrival)
        #expect(arrival.isPrefectureArrival)
        #expect(arrival.mapScope == .prefecture(code: "23"))
        let municipalities = selection(.region(.prefecture(code: "23")), focus: .municipalities)
        #expect(!municipalities.isPrefectureArrival)
        #expect(municipalities.mapScope == .prefecture(code: "23"))
        // 都道府県でない範囲では、切り替えが残っていても県のカードにしない。
        #expect(!selection(.region(.japan), focus: .arrival).isPrefectureArrival)
        #expect(selection(.town, focus: .arrival).mapScope == nil)
    }

    /// 1.8.0 (18): 県全体を塗って外形だけを描き、名前は県名だけ(「〇〇に来た！」は出さない)。数えるのは全国の都道府県((17)のまま)。
    @Test func 県のカードは県全体を外形だけで塗り名前は県名だけ() throws {
        let summary = makeSummary(visitedCodes: ["23101", "13101", "27102"])
        let aichi = try #require(summary.prefectures.first { $0.code == "23" })
        let content = RegionShareCardContent(arrival: aichi, summary: summary, areaCodes: ["23101", "23102"], date: .now)
        #expect(content.kind == .prefectureArrival)
        #expect(content.visitedCount == 3)
        #expect(content.totalCount == 4)
        #expect(content.visitedCodes == ["23101", "23102"])
        #expect(content.headline == "愛知県")
        let summaryOfCard = ShareCardSubject.region(content, map: nil).summary
        #expect(summaryOfCard.name == "愛知県")
        #expect(summaryOfCard.shape.drawsOuterOutlineOnly)
        #expect(summaryOfCard.shape.filledCodes == ["23101", "23102"])
        let stat = try #require(summaryOfCard.stat)
        #expect(stat.detail == "3 / 4 都道府県")
        #expect(!content.shareText.contains("来た"))
        #expect(content.shareText.hasPrefix("3/4都道府県を訪れました(愛知県も制覇) #よりみち\n"))
        #expect(content.shareText.hasSuffix(ShareCardContent.appStoreURL.absoluteString))
    }

    @Test func まだ訪れていない県も県名だけで制覇とは書かない() throws {
        let summary = makeSummary(visitedCodes: ["13101"])
        let aichi = try #require(summary.prefectures.first { $0.code == "23" })
        let content = RegionShareCardContent(arrival: aichi, summary: summary, areaCodes: [], date: .now)
        #expect(content.headline == "愛知県")
        #expect(content.shareText.hasPrefix("1/4都道府県を訪れました #よりみち\n"))
    }

    @Test func 都道府県をどこも訪れていなければ旅のはじまりとして書く() throws {
        let summary = makeSummary(visitedCodes: [])
        let aichi = try #require(summary.prefectures.first { $0.code == "23" })
        let content = RegionShareCardContent(arrival: aichi, summary: summary, areaCodes: [], date: .now)
        #expect(content.shareText.hasPrefix("よりみちで都道府県めぐりをはじめました #よりみち\n"))
    }

    @Test func 県内の市区町村のカードは制覇率が主役() throws {
        let summary = makeSummary(visitedCodes: ["23101"])
        let aichi = try #require(summary.prefectures.first { $0.code == "23" })
        let content = RegionShareCardContent(prefecture: aichi, date: .now)
        #expect(!ShareCardSubject.region(content, map: nil).summary.shape.drawsOuterOutlineOnly)
        let stat = try #require(ShareCardSubject.region(content, map: nil).summary.stat)
        #expect(stat.value == content.percentageText)
        #expect(stat.detail == "1 / 2 市区町村")
    }

    // MARK: - 図鑑の入口

    @Test func 街の写真の枠を越えるまでは文字付きで越えたら絵だけにする() {
        let threshold = MunicipalityShareEntryCollapse.threshold(hasHero: true, heroHeight: 172, topPadding: 16)
        #expect(threshold == 188)
        // 開いた直後は contentOffset.y == -contentInsets.top。
        #expect(!MunicipalityShareEntryCollapse.isCollapsed(contentOffsetY: -100, topInset: 100, threshold: threshold))
        #expect(!MunicipalityShareEntryCollapse.isCollapsed(contentOffsetY: 88, topInset: 100, threshold: threshold))
        #expect(MunicipalityShareEntryCollapse.isCollapsed(contentOffsetY: 89, topInset: 100, threshold: threshold))
    }

    @Test func 写真の無い画面は見出しを少し越えたら絵だけにする() {
        #expect(MunicipalityShareEntryCollapse.threshold(hasHero: false, heroHeight: 172, topPadding: 16) == 44)
    }

    // MARK: - 部品

    private func firstVisit(date: Date?) -> FirstVisitShareCardContent {
        FirstVisitShareCardContent(
            municipalityName: "名古屋市", prefectureName: "愛知県", progress: ExplorationCount(visited: 1, total: 2), firstVisitDate: date
        )
    }

    private func trivia(_ topic: TriviaShareCardContent.Topic) -> TriviaShareCardContent {
        TriviaShareCardContent(municipalityName: "名古屋市", prefectureName: "愛知県", topic: topic)
    }

    private func selection(
        _ target: ShareCardTarget, townKind: MunicipalityShareKind = .highlights, focus: PrefectureShareFocus = .municipalities
    ) -> ShareCardSelection {
        ShareCardSelection(target: target, townKind: townKind, spot: .first, fill: .municipalities, prefectureFocus: focus)
    }

    /// 4都道府県(北海道・東京都・愛知県・大阪府)に2市区町村ずつの架空のマスタ。
    private func makeSummary(visitedCodes: Set<String>) -> ExplorationSummary {
        let prefectures = [("01", "北海道"), ("13", "東京都"), ("23", "愛知県"), ("27", "大阪府")]
        let municipalities = prefectures.flatMap { code, name in
            ["101", "102"].map { suffix in
                ExplorationMunicipality(code: code + suffix, name: "\(name)\(suffix)町", prefectureCode: code, prefectureName: name, isPrefecture: false)
            }
        }
        return ExplorationProgressCalculator().summarize(municipalities: municipalities, visitedCodes: visitedCodes)
    }
}


