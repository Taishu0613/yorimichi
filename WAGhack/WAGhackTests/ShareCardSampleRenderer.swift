import CoreGraphics
import Foundation
import Testing
import SwiftData
import SwiftUI
import UIKit
@testable import WAGhack

/// 1.8.0 (17)の見本。県の線画で政令指定都市がまとまっているか・ピンが分かるかを、ポリゴン「大きく」で
/// 名古屋市中区(区のカード。名古屋市だけ区に分けて中区にピン／市区町村だけ)、名古屋市(市1つにまとめてピン)、
/// 岩倉市(名古屋市を区分けなしで描き、岩倉市にピン)、中区の線の地図で書き出す。
/// 並び(左右・重ねる)を1枚ずつ、ポリゴンとテキストを別々に動かした例を1枚、シェア画面全体を1枚。
/// ふだんのテストでは動かさない。
///
/// `TEST_RUNNER_SHARE_CARD_SAMPLE_DIR=/path/to/dir xcodebuild test -only-testing:WAGhackTests/ShareCardSampleRenderer ...`
/// 写真はアプリと同じくWikipediaの名古屋城の写真(`WikipediaImageService.spotPhoto`)を使う。取れなければ`SHARE_CARD_SAMPLE_PHOTO`、
/// それも無ければ空と海を描いた架空の写真。
@MainActor
struct ShareCardSampleRenderer {
    private static let outputDirectory = ProcessInfo.processInfo.environment["SHARE_CARD_SAMPLE_DIR"]

    @Test(.enabled(if: outputDirectory != nil))
    func 政令指定都市のまとめとピンと並びの見本を書き出す() async throws {
        let directory = URL(fileURLWithPath: try #require(Self.outputDirectory))
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let nagoyaPhoto = await Self.samplePhoto(spotName: "名古屋城", municipalityName: "名古屋市")

        let store = SilhouetteMapStore()
        let repository = BoundaryRepository.bundled()
        let manifest = try await repository.loadManifest()

        // 架空の旅(12都道府県、愛知県は市区町村の約半分)。県内の踏破率はここから取る。
        let all = try await repository.boundaries(
            in: manifest.files(in: .municipalities, lod: 0, intersecting: GeoBoundingBox(minLongitude: -180, minLatitude: -90, maxLongitude: 180, maxLatitude: 90)),
            pieceFilter: BoundaryPieceFilter(visibleWidthMeters: 700_000)
        )
        let entries = all.map {
            ExplorationMunicipality(
                // 見本に出すのは愛知県だけなので、県名はそこだけ入れる(ほかはコードのまま)。
                code: $0.code, name: $0.name, prefectureCode: $0.prefectureCode,
                prefectureName: $0.prefectureCode == "23" ? "愛知県" : $0.prefectureCode, isPrefecture: false
            )
        }
        let codes = entries.map(\.code)
        var visited: Set<String> = []
        for prefix in ["01", "04", "13", "14", "17", "22", "26", "27", "37", "40", "47"] {
            visited.formUnion(codes.filter { $0.hasPrefix(prefix) }.prefix(4))
        }
        let aichiCodes = codes.filter { $0.hasPrefix("23") }.sorted()
        visited.formUnion(aichiCodes.enumerated().filter { $0.offset.isMultiple(of: 2) }.map(\.element))
        let summary = ExplorationProgressCalculator().summarize(municipalities: entries, visitedCodes: visited)
        let aichi = try #require(summary.prefectures.first { $0.code == "23" })

        // 名古屋市(区を集めた地図)と、線の地図に使う愛知県の地図。
        let aichiBoundaries = try await repository.boundaries(
            in: manifest.files(in: .municipalities, lod: 2, prefectureCode: "23"),
            pieceFilter: BoundaryPieceFilter(visibleWidthMeters: 100_000)
        )
        let wards = aichiBoundaries.map(\.code).filter { $0.hasPrefix("231") && $0 != "23100" }
        let nagoya = ShareMunicipalityTarget(code: "23100", name: "名古屋市", prefectureName: "愛知県", wardCodes: Set(wards))
        await nagoya.loadMap(in: store)
        await nagoya.loadLocationMap(in: store)
        let nagoyaMap = try #require(nagoya.map(in: store))
        _ = try #require(store.shareLocationPrefectureMaps["23"])
        let shapes = Dictionary(uniqueKeysWithValues: ShareCardShapeMode.allCases.map { ($0, nagoya.locationShape(for: $0, in: store)) })

        // 名古屋市は初訪問のお祝いから開いた(初めて訪れた日が分かる)。箱の情報は県内の踏破率(初めの値)。
        let firstVisitDate = Calendar(identifier: .gregorian).date(from: DateComponents(year: 2026, month: 11, day: 28, hour: 12))
        let firstVisit = ShareCardSubject.firstVisit(
            FirstVisitShareCardContent(
                municipalityName: "名古屋市", prefectureName: "愛知県", progress: ExplorationCount(visited: 124, total: 1_918),
                firstVisitDate: firstVisitDate, prefectureProgress: aichi.progress, infoLine: .defaultLine
            ),
            map: nagoyaMap, highlightedCodes: nagoya.highlightedCodes(in: nagoyaMap)
        )
        let nagoyaSpots = YorimichiSpot.spots(fromJSON: Self.nagoyaSpotsJSON)

        // 区のカード(名古屋市中区)と、政令指定都市でない街(岩倉市)。どちらも初訪問のカードにする。
        let naka = ShareMunicipalityTarget(code: "23106", name: "名古屋市中区", prefectureName: "愛知県")
        let iwakura = ShareMunicipalityTarget(code: "23228", name: "岩倉市", prefectureName: "愛知県")
        func firstVisitCard(_ target: ShareMunicipalityTarget) async throws -> ShareCardSubject {
            await target.loadMap(in: store)
            let map = try #require(target.map(in: store))
            return .firstVisit(
                FirstVisitShareCardContent(
                    municipalityName: target.name, prefectureName: "愛知県", progress: ExplorationCount(visited: 124, total: 1_918),
                    firstVisitDate: firstVisitDate, prefectureProgress: aichi.progress, infoLine: .defaultLine
                ),
                map: map, highlightedCodes: target.highlightedCodes(in: map)
            )
        }
        let nakaCard = try await firstVisitCard(naka)
        let iwakuraCard = try await firstVisitCard(iwakura)
        func large(_ subject: ShareCardSubject, _ shape: ShareCardShape?, stacking: ShareCardStacking = .stacked) -> ShareCardModel {
            ShareCardModel(
                subject: subject, size: .story, photo: nagoyaPhoto, boxStyle: .whiteLine, arrangement: .standard, polygonStyle: .large,
                stacking: stacking, locationShape: shape
            )
        }

        // ポリゴン内容: 中区は県の中の位置(名古屋市だけ区に分ける)と市区町村だけ、名古屋市・岩倉市は県の中の位置。
        try write(large(nakaCard, naka.locationShape(for: .location, in: store)), name: "naka-location", in: directory)
        try write(large(nakaCard, nil), name: "naka-shapeOnly", in: directory)
        try write(large(firstVisit, shapes[.location] ?? nil), name: "nagoya-location", in: directory)
        try write(large(iwakuraCard, iwakura.locationShape(for: .location, in: store)), name: "iwakura-location", in: directory)
        // 線の地図(中区、県の中の位置)。
        let lineMap = ShareCardModel(
            subject: nakaCard, size: .story, photo: nagoyaPhoto, arrangement: .lineMap, position: .initial(for: .lineMap),
            locationShape: naka.locationShape(for: .location, in: store)
        )
        try write(lineMap, name: "naka-lineMap", in: directory)
        // 並び: 左右・重ねる(岩倉市、県の中の位置)。
        let iwakuraShape = iwakura.locationShape(for: .location, in: store)
        try write(large(iwakuraCard, iwakuraShape, stacking: .sideBySide), name: "iwakura-sideBySide", in: directory)
        try write(large(iwakuraCard, iwakuraShape, stacking: .overlaid), name: "iwakura-overlaid", in: directory)
        // ポリゴンとテキストを別々に動かした例: ポリゴンを小さくして右上へ、テキストは左下に寄せて少し上へ。
        var moved = large(iwakuraCard, iwakuraShape)
        moved.position = ShareCardPosition(
            placement: .bottomLeading, offset: CGSize(width: 0, height: -24), polygonOffset: CGSize(width: 110, height: -40), polygonScale: 0.6
        )
        try write(moved, name: "iwakura-moved", in: directory)

        let townSubject = MunicipalityShareSubject(
            target: nagoya, isVisited: true, highlightsText: Self.highlights, legendText: Self.legend, spots: nagoyaSpots,
            firstVisitDate: firstVisitDate
        )
        // シェア画面はレイアウト「標準」(箱の見た目・枠線が出る)・場所「県の中の位置」で撮る(最後に選んだものを覚えておくので、その値を入れておく)。
        UserDefaults.standard.set(ShareCardArrangement.standard.rawValue, forKey: ShareCardArrangement.storageKey)
        UserDefaults.standard.set(ShareCardShapeMode.location.rawValue, forKey: ShareCardShapeMode.storageKey)
        UserDefaults.standard.set(ShareCardPolygonStyle.large.rawValue, forKey: ShareCardPolygonStyle.storageKey)
        UserDefaults.standard.set(ShareCardStacking.stacked.rawValue, forKey: ShareCardStacking.storageKey)
        defer {
            for key in [ShareCardArrangement.storageKey, ShareCardShapeMode.storageKey, ShareCardPolygonStyle.storageKey, ShareCardStacking.storageKey] {
                UserDefaults.standard.removeObject(forKey: key)
            }
        }
        try await writeSheetSnapshot(townSubject: townSubject, photo: nagoyaPhoto, store: store, in: directory)
    }

    /// シェア画面全体(操作の並びが分かるよう、縦に長い窓に描く)。初訪問で開き、見出し「ポリゴンについて」「テキストについて」まで写るようにする。`ImageRenderer`ではセグメントやメニューが描けないので、
    /// 窓に載せて`drawHierarchy`で撮る。訪問記録は架空のもの(愛知県の2市区と東京都の1区)をメモリ上のデータベースに入れる。
    private func writeSheetSnapshot(
        townSubject: MunicipalityShareSubject, photo: UIImage, store: SilhouetteMapStore, in directory: URL
    ) async throws {
        let container = try ModelContainer(
            for: SavedPlace.self, Municipality.self, VisitedPrefecture.self,
            configurations: ModelConfiguration(isStoredInMemoryOnly: true)
        )
        let context = container.mainContext
        let rows = [("23101", "愛知県", "名古屋市千種区", "23"), ("23202", "愛知県", "岡崎市", "23"), ("23203", "愛知県", "一宮市", "23"), ("13101", "東京都", "千代田区", "13")]
        for (code, prefecture, name, prefectureCode) in rows {
            let municipality = Municipality(
                code: code, prefectureName: prefecture, municipalityName: name, prefectureKana: "", municipalityKana: "",
                isPrefecture: false, prefectureCode: prefectureCode, historyTrivia: "", famousThingsTrivia: ""
            )
            context.insert(municipality)
            if code != "23203" {
                context.insert(SavedPlace(address: name, latitude: 35, longitude: 137, municipality: municipality))
            }
        }
        try context.save()

        let entries: [(String, ShareCardSheetEntry)] = [
            ("sheet-trip-town", .town(townSubject, initialKind: .firstVisit)),
        ]
        for (name, entry) in entries {
            let sheet = ShareCardSheet(entry: entry, silhouetteStore: store, initialPhoto: photo)
                .modelContainer(container)
            let windowSize = CGSize(width: 402, height: 2_000)
            let scene = try #require(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
            let window = UIWindow(windowScene: scene)
            window.frame = CGRect(origin: .zero, size: windowSize)
            let host = UIHostingController(rootView: sheet)
            window.rootViewController = host
            window.isHidden = false
            // 地図の読み込みとカードの書き出しを待つ。
            try await Task.sleep(for: .seconds(4))
            let format = UIGraphicsImageRendererFormat()
            format.scale = 2
            let image = UIGraphicsImageRenderer(size: windowSize, format: format).image { _ in
                window.drawHierarchy(in: window.bounds, afterScreenUpdates: true)
            }
            window.isHidden = true
            try #require(image.pngData()).write(to: directory.appendingPathComponent("\(name).png"))
        }
    }

    private static let highlights = "名古屋市は、愛知県の県庁所在地で、中部地方の中心となる大都市だ。1610年に徳川家康が名古屋城を築き、清須の町をまるごと移した「清須越し」で町ができた。久屋大通と若宮大通は、幅100mの広い道路だ。熱田神宮には、三種の神器の一つ、草薙剣が祀られている。人口は東京23区、横浜市、大阪市に次ぐ多さだ。"
    /// 名古屋市のみどころのマスタ(市区町村マスタの「みどころ(JSON)」の列)の初めの3件。
    private static let nagoyaSpotsJSON = """
    [{"name":"名古屋城","category":"castle","action":"本丸御殿の障壁画を見る","reason":"金鯱の天守と復元御殿で尾張徳川の威光に触れられる城。"},
    {"name":"熱田神宮","category":"shrine","action":"森の参道を歩いて参拝する","reason":"草薙神剣を祀る、名古屋の信仰の中心となる古社。"},
    {"name":"大須商店街","category":"town","action":"古着と食べ歩きを楽しむ","reason":"門前町に古着とサブカルが混ざり合う名古屋らしい下町。"}]
    """
    private static let legend = "名古屋城の天守の金鯱は、何度も盗難にあった。1876年には鱗3枚がはがされ、1937年には北の鯱の鱗58枚から金が盗まれた。江戸時代には、盗賊の柿木金助が大凧に乗って天守に近づき、鯱の鱗を盗んだという話が作られ、歌舞伎でも演じられた。"

    /// アプリの図鑑と同じく、Wikipediaからその街の名所の写真を取る。
    private static func samplePhoto(spotName: String, municipalityName: String) async -> UIImage {
        if let photo = await WikipediaImageService.shared.spotPhoto(spotName: spotName, municipalityName: municipalityName),
           let (data, _) = try? await URLSession.shared.data(from: photo.imageURL),
           let image = UIImage(data: data) {
            return image
        }
        if let path = ProcessInfo.processInfo.environment["SHARE_CARD_SAMPLE_PHOTO"], let image = UIImage(contentsOfFile: path) {
            return image
        }
        return fakePhoto()
    }

    /// 架空の写真。夕方の空と海と岬(白い文字・黒い文字が読めるかを見るため、明るい空と暗い海の両方を入れる)。
    private static func fakePhoto() -> UIImage {
        let size = ShareCardSize.story.pixelSize
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        return UIGraphicsImageRenderer(size: size, format: format).image { context in
            let cg = context.cgContext
            let colors = [UIColor(red: 0.3, green: 0.5, blue: 0.82, alpha: 1), UIColor(red: 0.98, green: 0.76, blue: 0.52, alpha: 1)].map(\.cgColor)
            let gradient = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: colors as CFArray, locations: [0, 1])!
            cg.drawLinearGradient(gradient, start: .zero, end: CGPoint(x: 0, y: size.height * 0.62), options: [.drawsAfterEndLocation])
            UIColor(red: 0.12, green: 0.3, blue: 0.42, alpha: 1).setFill()
            cg.fill(CGRect(x: 0, y: size.height * 0.6, width: size.width, height: size.height * 0.4))
        }
    }

    private func write(_ model: ShareCardModel, name: String, in directory: URL) throws {
        let rendered = try #require(ShareCardRenderer.render(model))
        #expect(rendered.image.size.width * rendered.image.scale == model.size.pixelSize.width)
        let data = try #require(rendered.image.pngData())
        try data.write(to: directory.appendingPathComponent("\(name)-\(model.size.rawValue).png"))
    }
}
