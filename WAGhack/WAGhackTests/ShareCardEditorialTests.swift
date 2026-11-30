import Foundation
import Testing
import UIKit
@testable import WAGhack

/// 1.8.0 (14)の縦書き・線の地図のレイアウトの組み立て。箱を使わず、どの種類のカードも「名前・小さな行・数字と日付・本文」にそろえる。
@MainActor
struct ShareCardEditorialTests {
    @Test func 縦書きと線の地図は写真か動画を敷いたときだけで箱の見た目と枠線を使わない() {
        let card = ShareCardSubject.trivia(trivia(.highlights("城がある。")), map: nil, highlightedCodes: [])
        var model = ShareCardModel(subject: card, size: .story, boxStyle: .blackLine, arrangement: .vertical)
        #expect(!model.usesEditorialLayout)
        #expect(model.effectiveBoxStyle == .app)
        model.photo = UIImage()
        #expect(model.usesEditorialLayout)
        // 文字はいつも白、枠は使わない(アプリ名も白い字だけ)。
        #expect(model.effectiveBoxStyle == .whiteLine)
        #expect(model.effectiveBorder == .hidden)
        // 箱のレイアウトの大きな形・横の形・位置の形は出さない(線の地図だけ)。
        model.polygonStyle = .large
        #expect(!model.showsLargePolygon)
        model.polygonStyle = .beside
        #expect(model.besideShape == nil)
        // 動画のステッカーも同じ並び。
        var sticker = ShareCardModel(subject: card, size: .story, isVideoSticker: true, arrangement: .lineMap)
        #expect(sticker.usesPhotoLayout && sticker.usesEditorialLayout)
        sticker.arrangement = .standard
        #expect(!sticker.usesEditorialLayout && sticker.usesPhotoLayout)
    }

    @Test func 街のカードの線の地図は県の線画の中のその街で地図のカードは塗った地図() throws {
        let location = ShareCardShape(map: nil, filledCodes: ["23100"], outlineWidth: 0.4, placeholderSystemImage: "map.fill", isLocation: true)
        let town = ShareCardSubject.firstVisit(firstVisit(.nationwide), map: nil, highlightedCodes: ["23100"])
        #expect(ShareCardModel(subject: town, size: .story, photo: UIImage(), arrangement: .vertical, locationShape: location).lineMapShape.isLocation)
        // 県の地図がまだ無いときはその街の形。
        #expect(ShareCardModel(subject: town, size: .story, photo: UIImage(), arrangement: .vertical).lineMapShape.filledCodes == ["23100"])

        let summary = makeSummary(visitedCodes: ["23101"])
        let aichi = try #require(summary.prefectures.first { $0.code == "23" })
        let region = ShareCardSubject.region(RegionShareCardContent(prefecture: aichi, date: .now), map: nil)
        let regionModel = ShareCardModel(subject: region, size: .story, photo: UIImage(), arrangement: .lineMap, locationShape: location)
        #expect(!regionModel.lineMapShape.isLocation)
        #expect(regionModel.lineMapShape.filledCodes == ["23101"])
    }

    /// 1.8.0 (15): 縦書き・線の地図でもポリゴン「なし」なら線の地図を添えない。大きく・文章の横はどちらも添える。
    @Test func 縦書きと線の地図はポリゴンなしなら線の地図を添えない() {
        let card = ShareCardSubject.firstVisit(firstVisit(.nationwide), map: nil, highlightedCodes: ["23100"])
        var model = ShareCardModel(subject: card, size: .story, photo: UIImage(), arrangement: .vertical, polygonStyle: .large)
        #expect(model.showsLineMap)
        model.polygonStyle = .beside
        #expect(model.showsLineMap)
        model.polygonStyle = .none
        #expect(!model.showsLineMap)
    }

    /// 「都道府県だけ」の県の形は、線画のときに区画の境を描かず外形だけにする。
    @Test func 都道府県だけの形は外形だけの線画で描く() {
        let outline = ShareCardShape(map: nil, filledCodes: ["23100", "23201"], outlineWidth: 0.4, placeholderSystemImage: "map.fill", drawsOuterOutlineOnly: true)
        #expect(outline.drawsOuterOutlineOnly && !outline.isLocation)
        let town = ShareCardSubject.firstVisit(firstVisit(.nationwide), map: nil, highlightedCodes: ["23100"])
        let model = ShareCardModel(subject: town, size: .story, photo: UIImage(), arrangement: .lineMap, locationShape: outline)
        #expect(model.lineMapShape.drawsOuterOutlineOnly)
        #expect(model.shape.filledCodes == ["23100", "23201"])
    }

    @Test func 初訪問は県名と名前と選んだ数か日付() throws {
        let content = ShareCardSubject.firstVisit(firstVisit(.nationwide), map: nil, highlightedCodes: []).editorialContent()
        #expect(content.name == "名古屋市")
        #expect(content.subtitle == "愛知県")
        let percentage = ExplorationCount(visited: 124, total: 1_918).percentageText
        #expect(content.infoItems == ["全国 124 / \(1_918.formatted()) 市区町村", percentage])
        #expect(content.body == nil)

        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try #require(TimeZone(identifier: "Asia/Tokyo"))
        let date = try #require(calendar.date(from: DateComponents(year: 2026, month: 11, day: 28, hour: 9)))
        let dated = ShareCardSubject.firstVisit(firstVisit(.date, firstVisitDate: date), map: nil, highlightedCodes: [])
        #expect(dated.editorialContent(calendar: calendar).infoItems == ["初めて訪れた日", "2026年11月28日"])
    }

    @Test func スポットは名前がスポット名で小さな行が県と街で本文は全文() {
        let topic = TriviaShareCardContent.Topic.spot(name: "名古屋城", action: "本丸御殿の障壁画を見る", detail: "金鯱の天守と復元御殿の城。")
        let content = ShareCardSubject.trivia(trivia(topic), map: nil, highlightedCodes: []).editorialContent()
        #expect(content.name == "名古屋城")
        #expect(content.subtitle == "愛知県 名古屋市")
        // 1.8.0 (19)で「訪問済み」の印をやめた。
        #expect(content.infoItems.isEmpty)
        #expect(content.body == .init(heading: nil, lead: "本丸御殿の障壁画を見る", text: "金鯱の天守と復元御殿の城。", isLegend: false))
    }

    @Test func みどころと都市伝説は見出し付きの本文で都市伝説には諸説ありを添える() {
        let long = String(repeating: "長い本文。", count: 60)
        let highlights = ShareCardSubject.trivia(trivia(.highlights(long)), map: nil, highlightedCodes: []).editorialContent()
        #expect(highlights.name == "名古屋市")
        #expect(highlights.body?.heading == "みどころ")
        #expect(highlights.infoItems.isEmpty)
        // 本文は省略しない。
        #expect(highlights.body?.text == long)
        let legend = ShareCardSubject.trivia(trivia(.legend("金鯱が盗まれた。")), map: nil, highlightedCodes: []).editorialContent()
        #expect(legend.body?.isLegend == true)
        #expect(legend.body?.heading == "怪奇・都市伝説")
    }

    @Test func 県の制覇率は県名と制覇率と数と日付() throws {
        let summary = makeSummary(visitedCodes: ["23101"])
        let aichi = try #require(summary.prefectures.first { $0.code == "23" })
        let regionContent = RegionShareCardContent(prefecture: aichi, date: .now)
        let content = ShareCardSubject.region(regionContent, map: nil).editorialContent()
        #expect(content.name == "愛知県")
        #expect(content.subtitle == "市区町村めぐり")
        #expect(content.infoItems == ["制覇率 \(regionContent.percentageText)", "1 / 2 市区町村", regionContent.dateText])
        // 旅の写真の県のカードも名前は県名だけ(1.8.0 (18)。(17)までは「〇〇に来た！」)。
        let arrival = ShareCardSubject.region(
            RegionShareCardContent(arrival: aichi, summary: summary, areaCodes: [], date: .now), map: nil
        ).editorialContent()
        #expect(arrival.name == "愛知県")
    }

    @Test func 縦書きは長音を回しかっこを縦の字にして小さい字を寄せる() {
        #expect(ShareCardVerticalText.rotates("ー"))
        #expect(!ShareCardVerticalText.rotates("市"))
        #expect(ShareCardVerticalText.verticalForm(of: "「") == "﹁")
        #expect(ShareCardVerticalText.verticalForm(of: "名") == "名")
        #expect(ShareCardVerticalText.isSmallKana("ッ"))
        // 明朝は詰めずに少しあける。
        #expect(ShareCardVerticalText.step(for: .mincho) > ShareCardVerticalText.step(for: .gothic))
    }

    @Test func 動画のステッカーのピンチは範囲に収め寄せても大きさは残る() {
        let position = ShareCardPosition.initial.contentScaled(by: 3, from: 1)
        #expect(position.contentScale == ShareCardPosition.contentScaleRange.upperBound)
        #expect(position.contentScaled(by: 0.01, from: 1).contentScale == ShareCardPosition.contentScaleRange.lowerBound)
        #expect(position.placed(at: .topLeading).contentScale == position.contentScale)
    }

    // MARK: - 部品

    private func firstVisit(_ line: ShareCardInfoLine, firstVisitDate: Date? = nil) -> FirstVisitShareCardContent {
        FirstVisitShareCardContent(
            municipalityName: "名古屋市", prefectureName: "愛知県", progress: ExplorationCount(visited: 124, total: 1_918),
            firstVisitDate: firstVisitDate, prefectureProgress: ExplorationCount(visited: 12, total: 54), infoLine: line
        )
    }

    private func trivia(_ topic: TriviaShareCardContent.Topic) -> TriviaShareCardContent {
        TriviaShareCardContent(municipalityName: "名古屋市", prefectureName: "愛知県", topic: topic)
    }

    private func makeSummary(visitedCodes: Set<String>) -> ExplorationSummary {
        let municipalities = [("01", "北海道"), ("23", "愛知県")].flatMap { code, name in
            ["101", "102"].map { suffix in
                ExplorationMunicipality(code: code + suffix, name: "\(name)\(suffix)町", prefectureCode: code, prefectureName: name, isPrefecture: false)
            }
        }
        return ExplorationProgressCalculator().summarize(municipalities: municipalities, visitedCodes: visitedCodes)
    }
}
