import CoreGraphics
import Foundation
import Testing
import SwiftData
import SwiftUI
import UIKit
@testable import WAGhack

/// 1.8.0 (19)の見本。岩倉市の「県の中の位置」(市区町村の線なし(初期値)/あり)、名古屋市のみどころ(「訪問済み」が無いこと)、
/// 名古屋城のスポット(説明あり/なし)と、「市区町村の線」「説明を表示」が見えるシェア画面全体。ふだんのテストでは動かさない。
///
/// `TEST_RUNNER_SHARE_CARD_SAMPLE_DIR=/path/to/dir xcodebuild test -only-testing:WAGhackTests/ShareCardSampleRenderer ...`
/// 写真はアプリと同じくWikipediaの名所の写真(`WikipediaImageService.spotPhoto`)を使う。取れなければ`SHARE_CARD_SAMPLE_PHOTO`、
/// それも無ければ空と海を描いた架空の写真。
@MainActor
struct ShareCardSampleRenderer {
    private static let outputDirectory = ProcessInfo.processInfo.environment["SHARE_CARD_SAMPLE_DIR"]

    @Test(.enabled(if: outputDirectory != nil))
    func 県の中の位置と訪問済みの無い豆知識とスポットの説明の見本を書き出す() async throws {
        let directory = URL(fileURLWithPath: try #require(Self.outputDirectory))
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let nagoyaPhoto = await Self.samplePhoto(spotName: "名古屋城", municipalityName: "名古屋市")

        let store = SilhouetteMapStore()
        let repository = BoundaryRepository.bundled()
        let manifest = try await repository.loadManifest()
        let aichiBoundaries = try await repository.boundaries(
            in: manifest.files(in: .municipalities, lod: 0, intersecting: GeoBoundingBox(minLongitude: -180, minLatitude: -90, maxLongitude: 180, maxLatitude: 90)),
            pieceFilter: BoundaryPieceFilter(visibleWidthMeters: 700_000)
        ).filter { $0.prefectureCode == "23" }
        let codes = aichiBoundaries.map(\.code)

        // 岩倉市の初訪問のカード(写真、標準、ポリゴン「大きく」、県の中の位置)。市区町村の線は初期値のオフと、オンの2枚。
        let iwakura = ShareMunicipalityTarget(code: "23228", name: "岩倉市", prefectureName: "愛知県")
        await iwakura.loadMap(in: store)
        await iwakura.loadLocationMap(in: store)
        let iwakuraMap = try #require(iwakura.map(in: store))
        let firstVisitDate = Calendar(identifier: .gregorian).date(from: DateComponents(year: 2026, month: 11, day: 28, hour: 12))
        let iwakuraCard = ShareCardSubject.firstVisit(
            FirstVisitShareCardContent(
                municipalityName: "岩倉市", prefectureName: "愛知県", progress: ExplorationCount(visited: 124, total: 1_918),
                firstVisitDate: firstVisitDate, prefectureProgress: ExplorationCount(visited: 27, total: 54), infoLine: .defaultLine
            ),
            map: iwakuraMap, highlightedCodes: iwakura.highlightedCodes(in: iwakuraMap)
        )
        func large(_ subject: ShareCardSubject, _ shape: ShareCardShape?) -> ShareCardModel {
            ShareCardModel(
                subject: subject, size: .story, photo: nagoyaPhoto, boxStyle: .whiteLine, arrangement: .standard, polygonStyle: .large,
                position: .initial(for: .standard), locationShape: shape
            )
        }
        let iwakuraNoLines = try #require(iwakura.locationShape(for: .location, in: store))
        #expect(iwakuraNoLines.drawsOuterOutlineOnly && iwakuraNoLines.pin != nil)
        try write(large(iwakuraCard, iwakuraNoLines), name: "iwakura-location-noLines", in: directory)
        try write(large(iwakuraCard, iwakura.locationShape(for: .location, showsMunicipalityLines: true, in: store)), name: "iwakura-location-lines", in: directory)

        // 名古屋市のみどころ(県名だけで「訪問済み」が無い)と、名古屋城のスポット(説明あり・なし)。
        let wards = codes.filter { $0.hasPrefix("231") && $0 != "23100" }
        let nagoya = ShareMunicipalityTarget(code: "23100", name: "名古屋市", prefectureName: "愛知県", wardCodes: Set(wards))
        await nagoya.loadMap(in: store)
        let nagoyaMap = try #require(nagoya.map(in: store))
        let nagoyaShape = nagoya.locationShape(for: .location, in: store)
        let townSubject = MunicipalityShareSubject(
            target: nagoya, isVisited: true, highlightsText: Self.highlights, legendText: "",
            spots: YorimichiSpot.spots(fromJSON: Self.nagoyaSpotsJSON)
        )
        let blank = ShareCardCustomSpot(name: "", detail: "")
        func trivia(_ kind: MunicipalityShareKind, showsSpotDetail: Bool = true) throws -> ShareCardSubject {
            let topic = try #require(townSubject.topic(for: kind, spot: .first, customSpot: blank, showsSpotDetail: showsSpotDetail))
            return .trivia(
                TriviaShareCardContent(municipalityName: "名古屋市", prefectureName: "愛知県", topic: topic),
                map: nagoyaMap, highlightedCodes: nagoya.highlightedCodes(in: nagoyaMap)
            )
        }
        try write(large(trivia(.highlights), nagoyaShape), name: "nagoya-highlights", in: directory)
        try write(large(trivia(.spots), nagoyaShape), name: "nagoyajo-spot-detail", in: directory)
        try write(large(trivia(.spots, showsSpotDetail: false), nagoyaShape), name: "nagoyajo-spot-nameOnly", in: directory)

        // シェア画面はレイアウト「標準」・ポリゴン内容「県の中の位置」・テキスト内容「スポット」(名古屋城)で撮る
        // (最後に選んだものを覚えておくので、その値を入れておく)。
        let defaults: [String: Any] = [
            ShareCardArrangement.storageKey: ShareCardArrangement.standard.rawValue,
            ShareCardShapeMode.storageKey: ShareCardShapeMode.location.rawValue,
            ShareCardPolygonStyle.storageKey: ShareCardPolygonStyle.large.rawValue,
            ShareCardStacking.storageKey: ShareCardStacking.stacked.rawValue,
            ShareCardShapeMode.showsMunicipalityLinesStorageKey: false,
            ShareCardSpotChoice.showsDetailStorageKey: true,
        ]
        for (key, value) in defaults { UserDefaults.standard.set(value, forKey: key) }
        defer {
            for key in defaults.keys { UserDefaults.standard.removeObject(forKey: key) }
        }
        try await writeSheetSnapshot(townSubject: townSubject, photo: nagoyaPhoto, store: store, in: directory)
    }

    /// シェア画面全体(操作の並びが分かるよう、縦に長い窓に描く)。スポット(名古屋城)で開く。`ImageRenderer`ではセグメントやメニューが描けないので、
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
            ("sheet-spot", .town(townSubject, initialKind: .spots)),
        ]
        for (name, entry) in entries {
            let sheet = ShareCardSheet(entry: entry, silhouetteStore: store, initialPhoto: photo, initialSpot: .first)
                .modelContainer(container)
            let windowSize = CGSize(width: 402, height: 2_300)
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
