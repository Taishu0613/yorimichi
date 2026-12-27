import Testing
@testable import WAGhack

struct SpotPhotoArticleTests {
    @Test func スポットと同じ名前か末尾が同じ記事だけをスポットそのものとみなす() {
        #expect(WikimediaPhotoRanking.isSpotArticle(title: "石割桜", spotName: "石割桜"))
        #expect(WikimediaPhotoRanking.isSpotArticle(title: "千葉神社 (千葉市)", spotName: "千葉神社"))
        #expect(WikimediaPhotoRanking.isSpotArticle(title: "岩手銀行赤レンガ館", spotName: "赤レンガ館"))
        #expect(WikimediaPhotoRanking.isSpotArticle(title: "盛岡城", spotName: "盛岡城跡公園"))
        #expect(!WikimediaPhotoRanking.isSpotArticle(title: "岩手銀行", spotName: "岩手銀行赤レンガ館"))
        #expect(!WikimediaPhotoRanking.isSpotArticle(title: "清水三年坂美術館", spotName: "三年坂"))
    }

    @Test func 名前がぴったり同じ記事を優先し曖昧さ回避は使わない() {
        let titles = ["八坂神社 (曖昧さ回避)", "元八坂神社", "八坂神社"]
        #expect(WikimediaPhotoRanking.spotArticleTitle(in: titles, spotName: "八坂神社") == "八坂神社")
        #expect(WikimediaPhotoRanking.spotArticleTitle(in: ["東山区", "京都市"], spotName: "清水寺") == nil)
    }

    @Test func 名前の一部だけの記事は同じ場所とみなせるときだけ使う() {
        #expect(WikimediaPhotoRanking.isBroaderArticle(title: "松本城", spotName: "国宝松本城"))
        #expect(WikimediaPhotoRanking.isBroaderArticle(title: "高徳院", spotName: "高徳院の大仏"))
        #expect(!WikimediaPhotoRanking.isBroaderArticle(title: "岩手銀行", spotName: "岩手銀行赤レンガ館"))
        #expect(!WikimediaPhotoRanking.isBroaderArticle(title: "石割桜", spotName: "石割桜"))
        #expect(!WikimediaPhotoRanking.isBroaderArticle(title: "盛岡市", spotName: "石割桜"))
    }
}
