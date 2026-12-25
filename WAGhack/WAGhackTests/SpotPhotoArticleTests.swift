import Testing
@testable import WAGhack

struct SpotPhotoArticleTests {
    @Test func スポットの名前を丸ごと含む記事だけをスポットそのものとみなす() {
        #expect(WikimediaPhotoRanking.isSpotArticle(title: "石割桜", spotName: "石割桜"))
        #expect(WikimediaPhotoRanking.isSpotArticle(title: "千葉神社 (千葉市)", spotName: "千葉神社"))
        #expect(!WikimediaPhotoRanking.isSpotArticle(title: "岩手銀行", spotName: "岩手銀行赤レンガ館"))
    }

    @Test func 名前の一部だけの記事は同じ場所とみなせるときだけ使う() {
        #expect(WikimediaPhotoRanking.isBroaderArticle(title: "松本城", spotName: "国宝松本城"))
        #expect(WikimediaPhotoRanking.isBroaderArticle(title: "高徳院", spotName: "高徳院の大仏"))
        #expect(!WikimediaPhotoRanking.isBroaderArticle(title: "岩手銀行", spotName: "岩手銀行赤レンガ館"))
        #expect(!WikimediaPhotoRanking.isBroaderArticle(title: "石割桜", spotName: "石割桜"))
        #expect(!WikimediaPhotoRanking.isBroaderArticle(title: "盛岡市", spotName: "石割桜"))
    }
}
