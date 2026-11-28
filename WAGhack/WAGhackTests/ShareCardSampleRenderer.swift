import CoreGraphics
import Foundation
import Testing
import SwiftData
import SwiftUI
import UIKit
@testable import WAGhack

/// 1.8.0 (11)のカード(旅の写真・県の制覇率・全国の制覇率 × ポリゴン3種 × 寄せる位置)と、シェア画面全体の見本の画像を書き出す。
/// ふだんのテストでは動かさない。
///
/// `TEST_RUNNER_SHARE_CARD_SAMPLE_DIR=/path/to/dir xcodebuild test -only-testing:WAGhackTests/ShareCardSampleRenderer ...`
/// 写真はアプリと同じくWikipediaの名古屋城の写真(`WikipediaImageService.spotPhoto`)を使う。取れなければ`SHARE_CARD_SAMPLE_PHOTO`、
/// それも無ければ空と海を描いた架空の写真。
@MainActor
struct ShareCardSampleRenderer {
    private static let outputDirectory = ProcessInfo.processInfo.environment["SHARE_CARD_SAMPLE_DIR"]

    private struct Sample {
        let name: String
        let snapshotID: String
        let subject: ShareCardSubject
        let selection: ShareCardSelection
    }

    /// 1枚の見本の見た目(ポリゴン・位置・箱)。
    private struct Variant {
        let polygon: ShareCardPolygonStyle
        let placement: ShareCardPlacement
        var boxSize: ShareCardBoxSize = .standard
        var boxStyle: ShareCardBoxStyle = .whiteLine

        var name: String { "\(polygon.rawValue)-\(placement.rawValue)-\(boxSize.rawValue)-\(boxStyle.rawValue)" }
    }

    @Test(.enabled(if: outputDirectory != nil))
    func どのカードも見本の画像を書き出す() async throws {
        let directory = URL(fileURLWithPath: try #require(Self.outputDirectory))
        let squareDirectory = directory.appendingPathComponent("square")
        try FileManager.default.createDirectory(at: squareDirectory, withIntermediateDirectories: true)
        let photo = await Self.samplePhoto()

        let store = SilhouetteMapStore()
        let repository = BoundaryRepository.bundled()
        let manifest = try await repository.loadManifest()

        // 全国: 架空の旅(12都道府県、愛知県は市区町村の約半分)。
        await store.loadShareCardMapsIfNeeded()
        await store.loadJapanMapIfNeeded()
        let maps = try #require(store.shareCardMaps)
        let all = try await repository.boundaries(
            in: manifest.files(in: .municipalities, lod: 0, intersecting: GeoBoundingBox(minLongitude: -180, minLatitude: -90, maxLongitude: 180, maxLatitude: 90)),
            pieceFilter: BoundaryPieceFilter(visibleWidthMeters: 700_000)
        )
        let entries = all.map {
            ExplorationMunicipality(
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
        await store.loadSharePrefectureMapIfNeeded(code: "23")

        // 愛知県(県内の市区町村)は県の地図の区画で数え直す(全国のLOD0には無い細かい区画があるため)。
        let aichiBoundaries = try await repository.boundaries(
            in: manifest.files(in: .municipalities, lod: 2, prefectureCode: "23"),
            pieceFilter: BoundaryPieceFilter(visibleWidthMeters: 100_000)
        )
        let aichiEntries = aichiBoundaries.filter { !$0.code.hasSuffix("000") }.map {
            ExplorationMunicipality(code: $0.code, name: $0.name, prefectureCode: "23", prefectureName: "愛知県", isPrefecture: false)
        }
        let aichiVisited = Set(aichiEntries.map(\.code).sorted().enumerated().filter { $0.offset.isMultiple(of: 2) }.map(\.element))
        let aichiOnly = try #require(
            ExplorationProgressCalculator().summarize(municipalities: aichiEntries, visitedCodes: aichiVisited).prefectures.first
        )

        // 名古屋市(区を集めた地図)。
        let wards = aichiBoundaries.map(\.code).filter { $0.hasPrefix("231") && $0 != "23100" }
        let nagoya = ShareMunicipalityTarget(code: "23100", name: "名古屋市", prefectureName: "愛知県", wardCodes: Set(wards))
        await nagoya.loadMap(in: store)
        await nagoya.loadLocationMap(in: store)
        let nagoyaMap = try #require(nagoya.map(in: store))
        let nagoyaCodes = nagoya.highlightedCodes(in: nagoyaMap)
        let townSubject = MunicipalityShareSubject(
            target: nagoya, isVisited: true, highlightsText: Self.highlights, legendText: Self.legend, spots: []
        )
        let factory = ShareCardSubjectFactory(store: store, townSubject: townSubject, loadedScopes: [], isTownMapLoaded: true)
        let firstVisitDate = Calendar(identifier: .gregorian).date(from: DateComponents(year: 2026, month: 11, day: 28, hour: 12))

        let town = selection(.town)
        let samples: [Sample] = [
            Sample(
                name: "trip-nagoya-first-visit", snapshotID: nagoya.snapshotID,
                subject: .firstVisit(
                    FirstVisitShareCardContent(
                        municipalityName: "名古屋市", prefectureName: "愛知県", progress: ExplorationCount(visited: 124, total: 1_918),
                        firstVisitDate: firstVisitDate
                    ),
                    map: nagoyaMap, highlightedCodes: nagoyaCodes
                ),
                selection: town
            ),
            Sample(
                name: "trip-nagoya-highlights", snapshotID: nagoya.snapshotID,
                subject: .trivia(Self.trivia(.highlights(Self.highlights)), map: nagoyaMap, highlightedCodes: nagoyaCodes), selection: town
            ),
            Sample(
                name: "trip-aichi", snapshotID: "japan",
                subject: .region(RegionShareCardContent(nationwide: aichi, summary: summary, date: .now), map: maps.prefectureMap),
                selection: selection(.region(.prefecture(code: "23")), focus: .nationwide)
            ),
            Sample(
                name: "progress-aichi", snapshotID: "prefecture-23",
                subject: .region(RegionShareCardContent(prefecture: aichiOnly, date: .now), map: store.sharePrefectureMaps["23"]),
                selection: selection(.region(.prefecture(code: "23")))
            ),
            Sample(
                name: "progress-japan", snapshotID: "japan",
                subject: .japan(ShareCardContent(summary: summary, date: .now), fill: .municipalities, maps: maps),
                selection: selection(.region(.japan))
            ),
        ]

        // 縦長: ポリゴン3種を下に寄せたもの、寄せる位置を変えたもの(小さい箱・箱の見た目も混ぜる)。
        let storyVariants: [Variant] = [
            Variant(polygon: .large, placement: .bottom),
            Variant(polygon: .beside, placement: .bottom),
            Variant(polygon: .none, placement: .bottom),
            Variant(polygon: .large, placement: .bottomLeading, boxSize: .compact),
            Variant(polygon: .beside, placement: .top, boxStyle: .app),
            Variant(polygon: .none, placement: .center, boxSize: .compact, boxStyle: .blackLine),
            Variant(polygon: .large, placement: .bottomTrailing, boxSize: .compact),
            Variant(polygon: .beside, placement: .topLeading, boxSize: .compact),
        ]
        // 正方形は一部だけ。
        let squareVariants: [Variant] = [
            Variant(polygon: .large, placement: .bottom),
            Variant(polygon: .beside, placement: .center),
            Variant(polygon: .large, placement: .bottomLeading, boxSize: .compact),
        ]

        let snapshots = ShareMapSnapshotStore()
        for sample in samples {
            let locationShape = factory.locationShape(for: sample.selection)
            #expect(sample.selection.canShowLocation == (locationShape != nil))
            for size in ShareCardSize.allCases {
                let output = size == .story ? directory : squareDirectory
                var model = ShareCardModel(subject: sample.subject, size: size, photo: photo, locationShape: locationShape)
                for variant in size == .story ? storyVariants : squareVariants {
                    model.polygonStyle = variant.polygon
                    model.position = ShareCardPosition(placement: variant.placement)
                    model.boxSize = variant.boxSize
                    model.boxStyle = variant.boxStyle
                    try write(model, name: "\(sample.name)-photo-\(variant.name)", in: output)
                }
                guard size == .story else { continue }
                // 写真なし: (6)と同じ並び(アプリの色で描く)。
                let key = ShareMapSnapshotStore.Key(id: sample.snapshotID, box: ShareCardMapBox.box(for: sample.subject.mapBoxKind, size: size))
                if let map = sample.subject.mapForSnapshot {
                    await snapshots.loadBackdropIfNeeded(for: key, map: map)
                }
                var plain = ShareCardModel(subject: sample.subject, size: size, locationShape: locationShape)
                plain.backdrop = snapshots.backdrop(for: key)
                try write(plain, name: "\(sample.name)-map", in: output)
            }
        }

        // 指で動かした例(ドラッグで少し上へずらし、ピンチでポリゴンを大きく)。
        let draggedDirectory = directory.appendingPathComponent("dragged")
        try FileManager.default.createDirectory(at: draggedDirectory, withIntermediateDirectories: true)
        var dragged = ShareCardModel(
            subject: samples[1].subject, size: .story, photo: photo, boxStyle: .whiteLine, boxSize: .compact,
            locationShape: factory.locationShape(for: town)
        )
        dragged.position = ShareCardPosition(placement: .bottom, offset: CGSize(width: 0, height: -110), polygonScale: 1.2)
        try write(dragged, name: "trip-nagoya-highlights-dragged-up-scale1.2", in: draggedDirectory)
        dragged.position = ShareCardPosition(placement: .center, offset: .zero, polygonScale: 0.6)
        try write(dragged, name: "trip-nagoya-highlights-center-scale0.6", in: draggedDirectory)

        try await writeSheetSnapshots(townSubject: townSubject, photo: photo, store: store, in: directory)
    }

    /// シェア画面全体(操作の並びが分かるよう、縦に長い窓に描く)。`ImageRenderer`ではセグメントやメニューが描けないので、
    /// 窓に載せて`drawHierarchy`で撮る。訪問記録は架空のもの(愛知県の2市区と東京都の1区)をメモリ上のデータベースに入れる。
    private func writeSheetSnapshots(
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
            ("sheet-trip-town", .town(townSubject, initialKind: .highlights)),
            ("sheet-prefecture-progress", .region(.prefecture(code: "23"))),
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
    private static let legend = "名古屋城の天守の金鯱は、何度も盗難にあった。1876年には鱗3枚がはがされ、1937年には北の鯱の鱗58枚から金が盗まれた。江戸時代には、盗賊の柿木金助が大凧に乗って天守に近づき、鯱の鱗を盗んだという話が作られ、歌舞伎でも演じられた。"

    private static func trivia(_ topic: TriviaShareCardContent.Topic) -> TriviaShareCardContent {
        TriviaShareCardContent(municipalityName: "名古屋市", prefectureName: "愛知県", isVisited: true, topic: topic)
    }

    private func selection(_ target: ShareCardTarget, focus: PrefectureShareFocus = .municipalities) -> ShareCardSelection {
        ShareCardSelection(target: target, townKind: .firstVisit, spotIndex: 0, fill: .municipalities, prefectureFocus: focus)
    }

    /// アプリの図鑑と同じく、Wikipediaから名古屋城の写真を取る。
    private static func samplePhoto() async -> UIImage {
        if let photo = await WikipediaImageService.shared.spotPhoto(spotName: "名古屋城", municipalityName: "名古屋市"),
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

private extension ShareCardSubject {
    /// 本物の地図を撮る範囲を決める地図。全国は2種類の地図が同じ枠なので、市区町村の地図で撮る(シェア画面と同じ)。
    var mapForSnapshot: SilhouetteMap? {
        switch self {
        case .japan(_, _, let maps): maps.municipalityMap
        case .region(_, let map): map
        case .firstVisit(_, let map, _): map
        case .trivia(_, let map, _): map
        }
    }
}
