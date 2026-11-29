import CoreGraphics
import Foundation
import Testing
import SwiftData
import SwiftUI
import UIKit
@testable import WAGhack

/// 1.8.0 (18)の見本。旅の写真で「都道府県だけ」を選んだ県のカード(日本地図を出さず、その県の外形だけ。名前は県名だけ)を
/// 愛知県・東京都で、標準・縦書き・線の地図に分けて書き出す。ほかに、名古屋市のスポットの「カスタム」(自分で書いたスポット名と説明)と、
/// カスタムの入力欄が見えるシェア画面全体。ふだんのテストでは動かさない。
///
/// `TEST_RUNNER_SHARE_CARD_SAMPLE_DIR=/path/to/dir xcodebuild test -only-testing:WAGhackTests/ShareCardSampleRenderer ...`
/// 写真はアプリと同じくWikipediaの名所の写真(`WikipediaImageService.spotPhoto`)を使う。取れなければ`SHARE_CARD_SAMPLE_PHOTO`、
/// それも無ければ空と海を描いた架空の写真。
@MainActor
struct ShareCardSampleRenderer {
    private static let outputDirectory = ProcessInfo.processInfo.environment["SHARE_CARD_SAMPLE_DIR"]

    @Test(.enabled(if: outputDirectory != nil))
    func 県のカードとカスタムのスポットの見本を書き出す() async throws {
        let directory = URL(fileURLWithPath: try #require(Self.outputDirectory))
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let nagoyaPhoto = await Self.samplePhoto(spotName: "名古屋城", municipalityName: "名古屋市")
        let tokyoPhoto = await Self.samplePhoto(spotName: "東京タワー", municipalityName: "港区")

        let store = SilhouetteMapStore()
        let repository = BoundaryRepository.bundled()
        let manifest = try await repository.loadManifest()

        // 架空の旅(12都道府県、愛知県は市区町村の約半分)。県のカードの数(全国の都道府県)はここから取る。
        let all = try await repository.boundaries(
            in: manifest.files(in: .municipalities, lod: 0, intersecting: GeoBoundingBox(minLongitude: -180, minLatitude: -90, maxLongitude: 180, maxLatitude: 90)),
            pieceFilter: BoundaryPieceFilter(visibleWidthMeters: 700_000)
        )
        let prefectureNames = ["23": "愛知県", "13": "東京都"]
        let entries = all.map {
            ExplorationMunicipality(
                // 見本に出すのは愛知県・東京都だけなので、県名はそこだけ入れる(ほかはコードのまま)。
                code: $0.code, name: $0.name, prefectureCode: $0.prefectureCode,
                prefectureName: prefectureNames[$0.prefectureCode] ?? $0.prefectureCode, isPrefecture: false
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

        // 県のカード(シェア画面が作るのと同じく、県の地図の区画をすべて塗る)。
        func arrivalCard(_ code: String) async throws -> ShareCardSubject {
            await store.loadSharePrefectureMapIfNeeded(code: code)
            let map = try #require(store.sharePrefectureMaps[code])
            let prefecture = try #require(summary.prefectures.first { $0.code == code })
            let content = RegionShareCardContent(arrival: prefecture, summary: summary, areaCodes: Set(map.areas.map(\.code)), date: .now)
            return .region(content, map: map)
        }
        func model(_ subject: ShareCardSubject, photo: UIImage, arrangement: ShareCardArrangement) -> ShareCardModel {
            ShareCardModel(
                subject: subject, size: .story, photo: photo, boxStyle: .whiteLine, arrangement: arrangement, polygonStyle: .large,
                position: .initial(for: arrangement)
            )
        }
        let aichiCard = try await arrivalCard("23")
        let tokyoCard = try await arrivalCard("13")
        try write(model(aichiCard, photo: nagoyaPhoto, arrangement: .standard), name: "aichi-prefectureOnly-standard", in: directory)
        try write(model(aichiCard, photo: nagoyaPhoto, arrangement: .vertical), name: "aichi-prefectureOnly-vertical", in: directory)
        try write(model(tokyoCard, photo: tokyoPhoto, arrangement: .standard), name: "tokyo-prefectureOnly-standard", in: directory)
        try write(model(tokyoCard, photo: tokyoPhoto, arrangement: .lineMap), name: "tokyo-prefectureOnly-lineMap", in: directory)

        // 名古屋市のスポットの「カスタム」(県の中の位置、標準)。
        let wards = codes.filter { $0.hasPrefix("231") && $0 != "23100" }
        let nagoya = ShareMunicipalityTarget(code: "23100", name: "名古屋市", prefectureName: "愛知県", wardCodes: Set(wards))
        await nagoya.loadMap(in: store)
        await nagoya.loadLocationMap(in: store)
        let nagoyaMap = try #require(nagoya.map(in: store))
        let townSubject = MunicipalityShareSubject(
            target: nagoya, isVisited: true, highlightsText: Self.highlights, legendText: "",
            spots: YorimichiSpot.spots(fromJSON: Self.nagoyaSpotsJSON)
        )
        let customSpot = ShareCardCustomSpot(name: "大須の古着屋めぐり", detail: "レトロな古着を探して1日歩き回った")
        let topic = try #require(townSubject.topic(for: .spots, spot: .custom, customSpot: customSpot))
        let custom = ShareCardSubject.trivia(
            TriviaShareCardContent(municipalityName: "名古屋市", prefectureName: "愛知県", isVisited: true, topic: topic),
            map: nagoyaMap, highlightedCodes: nagoya.highlightedCodes(in: nagoyaMap)
        )
        var customModel = model(custom, photo: nagoyaPhoto, arrangement: .standard)
        customModel.locationShape = nagoya.locationShape(for: .location, in: store)
        try write(customModel, name: "nagoya-customSpot-standard", in: directory)

        // シェア画面はレイアウト「標準」・ポリゴン内容「県の中の位置」・テキスト内容「スポット」の「カスタム」で撮る
        // (最後に選んだもの・書いたものを覚えておくので、その値を入れておく)。
        let defaults: [String: String] = [
            ShareCardArrangement.storageKey: ShareCardArrangement.standard.rawValue,
            ShareCardShapeMode.storageKey: ShareCardShapeMode.location.rawValue,
            ShareCardPolygonStyle.storageKey: ShareCardPolygonStyle.large.rawValue,
            ShareCardStacking.storageKey: ShareCardStacking.stacked.rawValue,
            ShareCardCustomSpot.nameStorageKey: customSpot.name,
            ShareCardCustomSpot.detailStorageKey: customSpot.detail,
        ]
        for (key, value) in defaults { UserDefaults.standard.set(value, forKey: key) }
        defer {
            for key in defaults.keys { UserDefaults.standard.removeObject(forKey: key) }
        }
        try await writeSheetSnapshot(townSubject: townSubject, photo: nagoyaPhoto, store: store, in: directory)
    }

    /// シェア画面全体(操作の並びが分かるよう、縦に長い窓に描く)。スポットの「カスタム」で開き、入力欄まで写るようにする。`ImageRenderer`ではセグメントやメニューが描けないので、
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
            ("sheet-customSpot", .town(townSubject, initialKind: .spots)),
        ]
        for (name, entry) in entries {
            let sheet = ShareCardSheet(entry: entry, silhouetteStore: store, initialPhoto: photo, initialSpot: .custom)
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
