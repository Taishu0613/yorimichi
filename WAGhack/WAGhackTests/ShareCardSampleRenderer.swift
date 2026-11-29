import AVFoundation
import CoreGraphics
import Foundation
import Testing
import SwiftData
import SwiftUI
import UIKit
@testable import WAGhack

/// 1.8.0 (14)の見本。名古屋市の初訪問・スポット(名古屋城)、愛知県の制覇率を、縦書きと線の地図 × ゴシック／明朝で書き出し、
/// 形「大きく」の線画版を1枚、動画のステッカーの書き出し例(短いテスト動画)とその1コマ、シェア画面全体の見本を1枚書き出す。
/// ふだんのテストでは動かさない。
///
/// `TEST_RUNNER_SHARE_CARD_SAMPLE_DIR=/path/to/dir xcodebuild test -only-testing:WAGhackTests/ShareCardSampleRenderer ...`
/// 写真はアプリと同じくWikipediaの名古屋城の写真(`WikipediaImageService.spotPhoto`)を使う。取れなければ`SHARE_CARD_SAMPLE_PHOTO`、
/// それも無ければ空と海を描いた架空の写真。
@MainActor
struct ShareCardSampleRenderer {
    private static let outputDirectory = ProcessInfo.processInfo.environment["SHARE_CARD_SAMPLE_DIR"]

    @Test(.enabled(if: outputDirectory != nil))
    func 縦書きと線の地図と動画の見本を書き出す() async throws {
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
        let aichiMap = try #require(store.sharePrefectureMaps["23"])
        let locationShape = nagoya.locationShape(in: store)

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
        let spot = ShareCardSubject.trivia(
            Self.trivia(TriviaShareCardContent.spotTopic(try #require(nagoyaSpots.first))), map: nagoyaMap,
            highlightedCodes: nagoya.highlightedCodes(in: nagoyaMap)
        )
        let aichiProgress = ShareCardSubject.region(RegionShareCardContent(prefecture: aichi, date: .now), map: aichiMap)

        let cards: [(name: String, subject: ShareCardSubject, location: ShareCardShape?)] = [
            ("nagoya-firstVisit", firstVisit, locationShape),
            ("nagoya-spot", spot, locationShape),
            ("aichi-progress", aichiProgress, nil),
        ]
        for card in cards {
            for arrangement in [ShareCardArrangement.vertical, .lineMap] {
                for typeface in ShareCardTypeface.allCases {
                    let model = ShareCardModel(
                        subject: card.subject, size: .story, photo: nagoyaPhoto, arrangement: arrangement,
                        position: .initial(for: arrangement), locationShape: card.location, typeface: typeface
                    )
                    try write(model, name: "\(card.name)-\(arrangement.rawValue)-\(typeface.rawValue)", in: directory)
                }
            }
        }

        // 形「大きく」の線画版(標準の箱・白の線・県の中の位置)。
        let large = ShareCardModel(
            subject: firstVisit, size: .story, photo: nagoyaPhoto, boxStyle: .whiteLine, arrangement: .standard, polygonStyle: .large,
            locationShape: locationShape
        )
        try write(large, name: "nagoya-firstVisit-largeLineArt", in: directory)

        try await writeVideoSample(subject: firstVisit, location: locationShape, photo: nagoyaPhoto, in: directory)

        let townSubject = MunicipalityShareSubject(
            target: nagoya, isVisited: true, highlightsText: Self.highlights, legendText: Self.legend, spots: nagoyaSpots,
            firstVisitDate: firstVisitDate
        )
        // シェア画面はレイアウト「縦書き」を選んだ状態で撮る(最後に選んだものを覚えておくので、その値を入れておく)。
        UserDefaults.standard.set(ShareCardArrangement.vertical.rawValue, forKey: ShareCardArrangement.storageKey)
        defer { UserDefaults.standard.removeObject(forKey: ShareCardArrangement.storageKey) }
        try await writeSheetSnapshot(townSubject: townSubject, photo: nagoyaPhoto, store: store, in: directory)
    }

    /// 名古屋城の写真をゆっくり寄せていく3秒の縦長(1080×1920・30fps)のテスト動画に、縦書きの初訪問のステッカーを重ねて書き出し、
    /// その1.5秒目の1コマをPNGにする。
    private func writeVideoSample(subject: ShareCardSubject, location: ShareCardShape?, photo: UIImage, in directory: URL) async throws {
        let size = CGSize(width: 1080, height: 1920)
        let cgPhoto = try #require(photo.cgImage)
        let source = try await TestVideoMaker.make(naturalSize: size, framesPerSecond: 30, seconds: 3) { index, context, size in
            // 写真を画面いっぱいに敷き、1コマごとに少しずつ寄せる。
            let zoom = 1 + CGFloat(index) / 90 * 0.08
            let fill = max(size.width / CGFloat(cgPhoto.width), size.height / CGFloat(cgPhoto.height)) * zoom
            let drawn = CGSize(width: CGFloat(cgPhoto.width) * fill, height: CGFloat(cgPhoto.height) * fill)
            context.draw(cgPhoto, in: CGRect(x: (size.width - drawn.width) / 2, y: (size.height - drawn.height) / 2, width: drawn.width, height: drawn.height))
        }
        let clip = try await ShareVideoClip.load(url: source)
        let model = ShareCardModel(
            subject: subject, size: .story, isVideoSticker: true, arrangement: .vertical, position: .initial(for: .vertical),
            locationShape: location
        )
        let sticker = try #require(ShareCardRenderer.renderSticker(model, videoSize: clip.displaySize))
        let output = directory.appendingPathComponent("video-sticker-nagoya-vertical.mov")
        try await ShareVideoExporter.export(source: clip.url, timeRange: clip.timeRange, overlay: sticker, to: output)

        let properties = try await TestVideoMaker.properties(of: output)
        #expect(properties.displaySize == size)
        let generator = AVAssetImageGenerator(asset: AVURLAsset(url: output))
        generator.appliesPreferredTrackTransform = true
        generator.requestedTimeToleranceBefore = .zero
        generator.requestedTimeToleranceAfter = .zero
        let (frame, _) = try await generator.image(at: CMTime(seconds: 1.5, preferredTimescale: 600))
        let data = try #require(UIImage(cgImage: frame).pngData())
        try data.write(to: directory.appendingPathComponent("video-sticker-nagoya-vertical-frame.png"))
    }

    /// シェア画面全体(操作の並びが分かるよう、縦に長い窓に描く)。初訪問で開き、レイアウトの行と書体が写るようにする。`ImageRenderer`ではセグメントやメニューが描けないので、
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
            ("sheet-trip-town-vertical", .town(townSubject, initialKind: .firstVisit)),
        ]
        for (name, entry) in entries {
            let sheet = ShareCardSheet(entry: entry, silhouetteStore: store, initialPhoto: photo)
                .modelContainer(container)
            let windowSize = CGSize(width: 402, height: 1_500)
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

    private static func trivia(_ topic: TriviaShareCardContent.Topic) -> TriviaShareCardContent {
        TriviaShareCardContent(municipalityName: "名古屋市", prefectureName: "愛知県", isVisited: true, topic: topic)
    }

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
