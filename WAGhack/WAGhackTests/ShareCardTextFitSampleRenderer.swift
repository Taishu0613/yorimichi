import Foundation
import Testing
import UIKit
@testable import WAGhack

/// 1.8.1 (4)の見本。長い文(都市伝説・みどころ・長いスポット名・30文字のカスタム・長い区名)を、4つのレイアウト×縦長/正方形×
/// ポリゴン「大きく」/「文章の横」で書き出し、カードに「…」が出ないかを見る。ふだんのテストでは動かさない。
///
/// `TEST_RUNNER_SHARE_CARD_FIT_SAMPLE_DIR=/path/to/dir xcodebuild test -only-testing:WAGhackTests/ShareCardTextFitSampleRenderer ...`
/// 1枚ずつのPNGと、話題×大きさごとに8枚を並べた一覧(`grid-*.png`)を書き出す。
/// `SHARE_CARD_FIT_SAMPLE_SHEET_WAIT`(秒)を付けると、共有シートを開いてその秒数だけ待つ(外から`xcrun simctl io booted screenshot`で撮る)。
@MainActor
struct ShareCardTextFitSampleRenderer {
    private nonisolated static let outputDirectory = ProcessInfo.processInfo.environment["SHARE_CARD_FIT_SAMPLE_DIR"]
    private nonisolated static let sheetWait = Double(ProcessInfo.processInfo.environment["SHARE_CARD_FIT_SAMPLE_SHEET_WAIT"] ?? "")

    /// マスタでいちばん長い都市伝説(留寿都村、187字)。
    private static let longLegend = "「赤い靴 はいてた 女の子」――あの童謡の少女の母が開拓に入ったのが、留寿都村だといわれる。少女のモデルとされる岩崎きみの母かよは、夫とともに北海道の開拓農場に入るため、きみをアメリカ人宣教師夫妻に預けたという。作詞した野口雨情は、かよからこの話を聞いて詞を書いたとされる。この説には異論もあるが、村には母子の像「母思像」が立ち、毎年9月に「赤い靴のふる里祭り」が開かれる。"
    /// マスタでいちばん長いみどころ(牛久市、190字)。
    private static let longHighlights = "牛久市には、高さ120mの牛久大仏が立つ。青銅でできた立像としては世界一の高さで、ギネス世界記録にも認められた。1903年には神谷傳兵衛が牛久シャトーを開き、日本で本格的なワイン造りを始めた。河童の絵で知られる画家・小川芋銭は牛久沼のほとりに住んだ。牛久シャトーの赤れんがの建物は今も残る。横綱・稀勢の里のふるさとで、夏には「うしく河童祭り」が開かれる。牛久大仏は市の東部にある。"

    private struct Sample {
        let name: String
        let town: ShareMunicipalityTarget
        let subject: (SilhouetteMap?, Set<String>) -> ShareCardSubject
    }

    private static let firstVisitDate = Calendar(identifier: .gregorian).date(from: DateComponents(year: 2026, month: 12, day: 5, hour: 12))

    private static var samples: [Sample] {
        let rusutsu = ShareMunicipalityTarget(code: "01397", name: "留寿都村", prefectureName: "北海道")
        let ushiku = ShareMunicipalityTarget(code: "08219", name: "牛久市", prefectureName: "茨城県")
        let takasaki = ShareMunicipalityTarget(code: "10202", name: "高崎市", prefectureName: "群馬県")
        let kokurakita = ShareMunicipalityTarget(code: "40106", name: "北九州市小倉北区", prefectureName: "福岡県")
        let custom = ShareCardCustomSpot(
            name: ShareCardCustomSpot.limited("旦過市場でぬか炊きと大学いもを食べ歩きして小倉城まで散歩した日"),
            detail: ShareCardCustomSpot.limited("朝から晩まで小倉の街を歩き回って、おいしいものを全部食べてきた。")
        )
        func trivia(_ town: ShareMunicipalityTarget, _ topic: TriviaShareCardContent.Topic) -> (SilhouetteMap?, Set<String>) -> ShareCardSubject {
            { map, codes in
                .trivia(TriviaShareCardContent(municipalityName: town.name, prefectureName: town.prefectureName, topic: topic), map: map, highlightedCodes: codes)
            }
        }
        return [
            Sample(name: "legend", town: rusutsu, subject: trivia(rusutsu, .legend(longLegend))),
            Sample(name: "highlights", town: ushiku, subject: trivia(ushiku, .highlights(longHighlights))),
            Sample(
                name: "spot", town: takasaki,
                subject: trivia(takasaki, .spot(name: "株式会社 原田 本社工場 シャトー・デュ・エスポワール", action: "ラスクの工場を見学する", detail: "高崎発の人気洋菓子を製造現場で知れる。"))
            ),
            Sample(name: "custom", town: kokurakita, subject: trivia(kokurakita, custom.topic)),
            Sample(name: "firstVisit", town: kokurakita) { map, codes in
                .firstVisit(
                    FirstVisitShareCardContent(
                        municipalityName: kokurakita.name, prefectureName: kokurakita.prefectureName,
                        progress: ExplorationCount(visited: 1_234, total: 1_918), firstVisitDate: firstVisitDate,
                        prefectureProgress: ExplorationCount(visited: 12, total: 60), infoLine: .defaultLine
                    ),
                    map: map, highlightedCodes: codes
                )
            },
        ]
    }

    @Test(.enabled(if: outputDirectory != nil))
    func 長い文のカードの見本を書き出す() async throws {
        let directory = URL(fileURLWithPath: try #require(Self.outputDirectory))
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let store = SilhouetteMapStore()
        let photo = Self.fakePhoto()
        let arrangements: [ShareCardArrangement] = [.standard, .compact, .vertical, .lineMap]
        let polygonStyles: [ShareCardPolygonStyle] = [.large, .beside]

        for sample in Self.samples {
            await sample.town.loadMap(in: store)
            await sample.town.loadLocationMap(for: .location, in: store)
            let map = sample.town.map(in: store)
            let codes = map.map { sample.town.highlightedCodes(in: $0) } ?? []
            let shape = sample.town.locationShape(for: .location, in: store)
            for size in ShareCardSize.allCases {
                var cells: [UIImage] = []
                for polygonStyle in polygonStyles {
                    for arrangement in arrangements {
                        let model = ShareCardModel(
                            subject: sample.subject(map, codes), size: size, photo: photo, boxStyle: .whiteLine, arrangement: arrangement,
                            polygonStyle: polygonStyle, position: .initial(for: arrangement), locationShape: shape
                        )
                        let image = try #require(ShareCardRenderer.render(model)).image
                        let name = "\(sample.name)-\(size.rawValue)-\(arrangement.rawValue)-\(polygonStyle.rawValue)"
                        try #require(image.pngData()).write(to: directory.appendingPathComponent("\(name).png"))
                        cells.append(image)
                    }
                }
                try #require(Self.grid(cells, columns: arrangements.count, cellSize: size.pointSize).pngData())
                    .write(to: directory.appendingPathComponent("grid-\(sample.name)-\(size.rawValue).png"))
            }
        }
    }

    /// 共有シート(1枚のカード・まとめて書き出し)を開いて待つ。外から撮る。
    @Test(.enabled(if: outputDirectory != nil && sheetWait != nil))
    func 共有シートを開いて待つ() async throws {
        let wait = try #require(Self.sheetWait)
        let store = SilhouetteMapStore()
        let sample = Self.samples[0]
        await sample.town.loadMap(in: store)
        let map = sample.town.map(in: store)
        let model = ShareCardModel(
            subject: sample.subject(map, map.map { sample.town.highlightedCodes(in: $0) } ?? []), size: .story, photo: Self.fakePhoto(),
            boxStyle: .whiteLine, arrangement: .lineMap, polygonStyle: .large, position: .initial(for: .lineMap)
        )
        let card = try #require(ShareCardRenderer.render(model))
        print("SHEET_SAMPLE single")
        ShareCardActivity.present(card)
        try await Task.sleep(for: .seconds(wait))
        await Self.dismissPresented()
        print("SHEET_SAMPLE multiple")
        ShareCardActivity.present(files: [.image(card.image), .image(card.image)], message: model.subject.shareText, title: model.subject.shareTitle)
        try await Task.sleep(for: .seconds(wait))
        await Self.dismissPresented()
    }

    private static func dismissPresented() async {
        let window = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.flatMap(\.windows).first(where: \.isKeyWindow)
        await withCheckedContinuation { continuation in
            guard let presented = window?.rootViewController?.presentedViewController else {
                continuation.resume()
                return
            }
            presented.dismiss(animated: false) { continuation.resume() }
        }
    }

    /// カードを縮めて格子に並べる(1枚はカードのptの大きさ)。
    private static func grid(_ images: [UIImage], columns: Int, cellSize: CGSize) -> UIImage {
        let gap: CGFloat = 8
        let rows = (images.count + columns - 1) / columns
        let size = CGSize(
            width: CGFloat(columns) * cellSize.width + CGFloat(columns - 1) * gap,
            height: CGFloat(rows) * cellSize.height + CGFloat(rows - 1) * gap
        )
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1.5
        return UIGraphicsImageRenderer(size: size, format: format).image { context in
            UIColor.darkGray.setFill()
            context.fill(CGRect(origin: .zero, size: size))
            for (index, image) in images.enumerated() {
                let origin = CGPoint(
                    x: CGFloat(index % columns) * (cellSize.width + gap), y: CGFloat(index / columns) * (cellSize.height + gap)
                )
                image.draw(in: CGRect(origin: origin, size: cellSize))
            }
        }
    }

    /// 架空の写真。明るい空と暗い海(白い字が明るい所でも読めるかを見るため)。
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
}
