import Foundation
import Testing
@testable import WAGhack

struct WikimediaPhotoAreaTests {
    @Test func 街と都道府県の名前から地名の確かさを決める() {
        #expect(match("弁天島 北海道泊村の海岸", "北海道", "泊村") == .municipality)
        #expect(match("benten island|beaches of hokkaidō", "北海道", "泊村") == .prefecture)
        #expect(match("東海テラパーク、建物正面", "茨城県", "東海村") == .unknown)
    }

    @Test func 別の場所の地名がある写真は使わない() {
        #expect(match("benten island 弁天島 広島県福山市", "北海道", "泊村") == nil)
        #expect(match("komainu, ishikawa prefecture", "千葉県", "四街道市") == nil)
        #expect(match("皇産霊神社 千葉県九十九里町", "千葉県", "四街道市") == nil)
        #expect(match("千葉県内の町並み", "千葉県", "四街道市") == .prefecture)
    }

    @Test func 題名の括弧書きが別の市区町村なら別の場所とみなす() {
        #expect(namesOtherPlace("弁天島 (稚内市)", "北海道", "泊村"))
        #expect(namesOtherPlace("八幡神社 (千葉県)", "埼玉県", "川越市"))
        #expect(!namesOtherPlace("千葉神社 (千葉市)", "千葉県", "千葉市中央区"))
        #expect(!namesOtherPlace("弁天島 (曖昧さ回避)", "北海道", "泊村"))
        #expect(!namesOtherPlace("弁天島", "北海道", "泊村"))
    }

    @Test func 似た文字の並びを別の地名と取り違えない() {
        #expect(match("八坂神社 東京都", "京都府", "京都市東山区") == nil)
        #expect(match("八坂神社 京都の夏", "京都府", "京都市東山区") == .prefecture)
        #expect(match("premier view", "三重県", "津市") == .unknown)
        #expect(match("castle in tsu, mie", "三重県", "津市") == .prefecture)
    }

    @Test func 検索の順位より地名の確かな写真を先に使う() {
        let candidates = [candidate("1", "永明寺"), candidate("2", "永明寺 群馬県"), candidate("3", "永明寺 群馬県邑楽町")]
        #expect(best(candidates) == "3")
        #expect(best(Array(candidates.prefix(2))) == "2")
        #expect(best(Array(candidates.prefix(1))) == "1")
        #expect(best([candidate("4", "永明寺 島根県津和野町")]) == nil)
    }

    private func match(_ text: String, _ prefecture: String, _ municipality: String) -> WikimediaPhotoArea.Match? {
        WikimediaPhotoArea.match(in: text, prefectureName: prefecture, municipalityName: municipality)
    }

    private func namesOtherPlace(_ title: String, _ prefecture: String, _ municipality: String) -> Bool {
        WikimediaPhotoArea.namesOtherPlace(articleTitle: title, prefectureName: prefecture, municipalityName: municipality)
    }

    private func best(_ candidates: [WikimediaPhotoCandidate]) -> String? {
        WikimediaPhotoRanking.bestSpotPhoto(
            in: candidates, spotName: "永明寺", prefectureName: "群馬県", municipalityName: "邑楽町"
        )?.fileTitle
    }

    private func candidate(_ title: String, _ text: String) -> WikimediaPhotoCandidate {
        let url = URL(string: "https://example.com/photo.jpg")!
        let photo = WikimediaPhoto(
            fileTitle: title, imageURL: url, width: 1200, height: 800,
            attribution: PhotoAttribution(author: nil, licenseName: "CC0", licenseURL: nil, filePageURL: url)
        )
        return WikimediaPhotoCandidate(photo: photo, mimeType: "image/jpeg", searchableText: text)
    }
}
