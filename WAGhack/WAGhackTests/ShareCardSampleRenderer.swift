import CoreGraphics
import Foundation
import MapKit
import Testing
import SwiftData
import SwiftUI
import UIKit
@testable import WAGhack

/// 1.8.0 (22)の見本。名古屋市中区の「市の中の位置」、渋谷区の「23区内の位置」と「県の中の位置」(市区町村の線は初期値のオフ)、
/// 渋谷区で開いたシェア画面全体(ポリゴン内容に「23区内の位置」が出ること)と、東京23区を紫で縁取った地図。ふだんのテストでは動かさない。
///
/// `TEST_RUNNER_SHARE_CARD_SAMPLE_DIR=/path/to/dir xcodebuild test -only-testing:WAGhackTests/ShareCardSampleRenderer ...`
/// 写真はアプリと同じくWikipediaの名所の写真(`WikipediaImageService.spotPhoto`)を使う。取れなければ`SHARE_CARD_SAMPLE_PHOTO`、
/// それも無ければ空と海を描いた架空の写真。
@MainActor
struct ShareCardSampleRenderer {
    private nonisolated static let outputDirectory = ProcessInfo.processInfo.environment["SHARE_CARD_SAMPLE_DIR"]

    @Test(.enabled(if: outputDirectory != nil))
    func 市の中の位置と23区内の位置の見本を書き出す() async throws {
        let directory = URL(fileURLWithPath: try #require(Self.outputDirectory))
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let store = SilhouetteMapStore()
        let firstVisitDate = Calendar(identifier: .gregorian).date(from: DateComponents(year: 2026, month: 12, day: 2, hour: 12))

        /// 初訪問のカード(写真、標準、白の線、ポリゴン「大きく」)。
        func firstVisitCard(
            _ town: ShareMunicipalityTarget, photo: UIImage, mode: ShareCardShapeMode
        ) async throws -> ShareCardModel {
            await town.loadMap(in: store)
            await town.loadLocationMap(for: mode, in: store)
            let map = try #require(town.map(in: store))
            let shape = try #require(town.locationShape(for: mode, in: store))
            #expect(shape.drawsOuterOutlineOnly && shape.pin != nil)
            let subject = ShareCardSubject.firstVisit(
                FirstVisitShareCardContent(
                    municipalityName: town.name, prefectureName: town.prefectureName, progress: ExplorationCount(visited: 124, total: 1_918),
                    firstVisitDate: firstVisitDate, prefectureProgress: ExplorationCount(visited: 12, total: 62), infoLine: .defaultLine
                ),
                map: map, highlightedCodes: town.highlightedCodes(in: map)
            )
            return ShareCardModel(
                subject: subject, size: .story, photo: photo, boxStyle: .whiteLine, arrangement: .standard, polygonStyle: .large,
                position: .initial(for: .standard), locationShape: shape
            )
        }

        let naka = ShareMunicipalityTarget(code: "23106", name: "名古屋市中区", prefectureName: "愛知県")
        let nakaPhoto = await Self.samplePhoto(spotName: "名古屋城", prefectureName: "愛知県", municipalityName: "名古屋市")
        try write(await firstVisitCard(naka, photo: nakaPhoto, mode: .cityLocation), name: "nagoya-naka-cityLocation", in: directory)

        let shibuya = ShareMunicipalityTarget(code: "13113", name: "渋谷区", prefectureName: "東京都")
        let shibuyaPhoto = await Self.samplePhoto(spotName: "明治神宮", prefectureName: "東京都", municipalityName: "渋谷区")
        try write(await firstVisitCard(shibuya, photo: shibuyaPhoto, mode: .cityLocation), name: "shibuya-wardsLocation", in: directory)
        try write(await firstVisitCard(shibuya, photo: shibuyaPhoto, mode: .location), name: "shibuya-prefectureLocation", in: directory)

        // シェア画面はレイアウト「標準」・ポリゴン内容「23区内の位置」・初訪問で撮る(最後に選んだものを覚えておくので、その値を入れておく)。
        let defaults: [String: Any] = [
            ShareCardArrangement.storageKey: ShareCardArrangement.standard.rawValue,
            ShareCardShapeMode.storageKey: ShareCardShapeMode.cityLocation.rawValue,
            ShareCardPolygonStyle.storageKey: ShareCardPolygonStyle.large.rawValue,
            ShareCardStacking.storageKey: ShareCardStacking.stacked.rawValue,
            ShareCardShapeMode.showsMunicipalityLinesStorageKey: false,
        ]
        for (key, value) in defaults { UserDefaults.standard.set(value, forKey: key) }
        defer {
            for key in defaults.keys { UserDefaults.standard.removeObject(forKey: key) }
        }
        let townSubject = MunicipalityShareSubject(target: shibuya, isVisited: true, highlightsText: "", legendText: "", spots: [])
        try await writeSheetSnapshot(townSubject: townSubject, initialKind: .firstVisit, photo: shibuyaPhoto, store: store, in: directory)
    }

    /// メインの地図で、訪れた東京23区を紫で縁取り・薄く塗った見本(1.8.0 (22))。アプリと同じ`MunicipalityPuzzleLayer`を
    /// 23区が入る範囲の地図に載せ、窓に出して待つ。地図のタイルは`drawHierarchy`では写らないことがあるので、
    /// 待っている間に外から`xcrun simctl io booted screenshot`でも撮る(`SHARE_CARD_SAMPLE_MAP_WAIT`秒、既定は8秒)。
    /// `SHARE_CARD_SAMPLE_MAP_STYLE=dark`でダークモードの窓に出す(1.8.0 (23)。既定はライト)。
    /// 縁の重なりを見るため、`SHARE_CARD_SAMPLE_MAP_REGION=緯度,経度,幅(度)`で範囲を、`SHARE_CARD_SAMPLE_MAP_CURRENT=<コード>`で
    /// 現在地の市区町村を変えられる(1.8.0 (24))。
    @Test(.enabled(if: outputDirectory != nil))
    func 東京23区を紫で縁取った地図の見本を書き出す() async throws {
        let directory = URL(fileURLWithPath: try #require(Self.outputDirectory))
        let wait = Double(ProcessInfo.processInfo.environment["SHARE_CARD_SAMPLE_MAP_WAIT"] ?? "") ?? 8
        let environment = ProcessInfo.processInfo.environment
        let regionValues = (environment["SHARE_CARD_SAMPLE_MAP_REGION"] ?? "35.69,139.74,0.42").split(separator: ",").compactMap { Double($0) }
        let region = MKCoordinateRegion(
            center: CLLocationCoordinate2D(latitude: regionValues[0], longitude: regionValues[1]),
            span: MKCoordinateSpan(latitudeDelta: regionValues[2], longitudeDelta: regionValues[2])
        )
        let windowSize = CGSize(width: 402, height: 874)
        let puzzleStore = MunicipalityPuzzleStore()
        let topLeft = MKMapPoint(CLLocationCoordinate2D(
            latitude: region.center.latitude + region.span.latitudeDelta / 2, longitude: region.center.longitude - region.span.longitudeDelta / 2
        ))
        let bottomRight = MKMapPoint(CLLocationCoordinate2D(
            latitude: region.center.latitude - region.span.latitudeDelta / 2, longitude: region.center.longitude + region.span.longitudeDelta / 2
        ))
        let visibleRect = MKMapRect(x: topLeft.x, y: topLeft.y, width: bottomRight.x - topLeft.x, height: bottomRight.y - topLeft.y)
        let scale = BoundaryMapScale(visibleRect: visibleRect, mapWidthPoints: windowSize.width)
        puzzleStore.showRegion(region, scale: scale)
        // 渋谷区・新宿区・千代田区と、横浜市西区・川崎市川崎区(政令指定都市の青と見比べるため)を訪れたことにする。
        var visited: Set<String> = ["13113", "13104", "13101", "14103", "14131"]
        var completedCities: Set<String> = []
        var completedPrefectures: Set<String> = []
        // `SHARE_CARD_SAMPLE_MAP_COMPLETE=1`で、川崎市・23区・神奈川県を制覇したことにする(金色の見本、1.8.0 (27))。
        // 区のコードはここでは要らない(23区だけ、金色の判定に全区のコードを使う)。
        if environment["SHARE_CARD_SAMPLE_MAP_COMPLETE"] == "1" {
            visited.formUnion(TokyoSpecialWards.codes)
            completedCities = [DesignatedCity.key(prefectureCode: "14", cityName: "川崎市")]
            completedPrefectures = ["14"]
        }
        let view = TokyoSpecialWardsMapSample(
            store: puzzleStore, region: region, visitedCodes: visited,
            designatedCities: DesignatedCityMapState(
                visitedKeys: [
                    DesignatedCity.key(prefectureCode: "14", cityName: "横浜市"), DesignatedCity.key(prefectureCode: "14", cityName: "川崎市"),
                ],
                completedKeys: completedCities
            ),
            currentCode: environment["SHARE_CARD_SAMPLE_MAP_CURRENT"],
            completedPrefectureCodes: completedPrefectures
        )
        let scene = try #require(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        window.frame = CGRect(origin: .zero, size: windowSize)
        window.rootViewController = UIHostingController(rootView: view)
        window.windowLevel = .alert + 1
        window.overrideUserInterfaceStyle = ProcessInfo.processInfo.environment["SHARE_CARD_SAMPLE_MAP_STYLE"] == "dark" ? .dark : .light
        window.makeKeyAndVisible()
        try await Task.sleep(for: .seconds(wait))
        #expect(!puzzleStore.frameLines.isEmpty)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 2
        let image = UIGraphicsImageRenderer(size: windowSize, format: format).image { _ in
            window.drawHierarchy(in: window.bounds, afterScreenUpdates: true)
        }
        window.isHidden = true
        try #require(image.pngData()).write(to: directory.appendingPathComponent("map-tokyo-wards-drawHierarchy.png"))
    }

    /// シェア画面全体(操作の並びが分かるよう、縦に長い窓に描く)。スポット(名古屋城)で開く。`ImageRenderer`ではセグメントやメニューが描けないので、
    /// 窓に載せて`drawHierarchy`で撮る。訪問記録は架空のもの(愛知県の2市区と東京都の1区)をメモリ上のデータベースに入れる。
    private func writeSheetSnapshot(
        townSubject: MunicipalityShareSubject, initialKind: MunicipalityShareKind, photo: UIImage, store: SilhouetteMapStore, in directory: URL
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
            ("sheet-\(initialKind.rawValue)", .town(townSubject, initialKind: initialKind)),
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
    private static func samplePhoto(spotName: String, prefectureName: String, municipalityName: String) async -> UIImage {
        if let photo = await WikipediaImageService.shared.spotPhoto(
            spotName: spotName, prefectureName: prefectureName, municipalityName: municipalityName
        ),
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

/// メインの地図と同じ重ね方で、23区の縁取りを見る地図(見本用)。
private struct TokyoSpecialWardsMapSample: View {
    let store: MunicipalityPuzzleStore
    let region: MKCoordinateRegion
    let visitedCodes: Set<String>
    let designatedCities: DesignatedCityMapState
    let currentCode: String?
    let completedPrefectureCodes: Set<String>

    var body: some View {
        Map(initialPosition: .region(region)) {
            MunicipalityPuzzleLayer(
                municipalityPieces: store.municipalityPieces,
                municipalityPieceStrokes: store.municipalityPieceStrokes,
                municipalityMeshLines: store.municipalityMeshLines,
                showsMunicipalityMesh: store.showsUnvisitedMunicipalities,
                prefectureBorders: store.prefectureBorders,
                prefectureAreas: store.prefectureAreas,
                visitedCodes: visitedCodes,
                designatedCityOutlines: store.designatedCityOutlines,
                designatedCities: designatedCities,
                frameLines: store.frameLines,
                completedPrefectureCodes: completedPrefectureCodes,
                currentCode: currentCode,
                prefectureConquestLevels: nil,
                emphasis: nil,
                lineWidths: store.lineWidths
            )
        }
    }
}
