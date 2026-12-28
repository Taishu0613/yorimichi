import Testing
@testable import WAGhack

struct WikimediaPhotoAreaTests {
    @Test func 街か都道府県の名前がある写真だけを認める() {
        #expect(mentions("弁天島 北海道泊村の海岸", "北海道", "泊村"))
        #expect(mentions("benten island|beaches of hokkaidō", "北海道", "泊村"))
        #expect(!mentions("benten island fukuyama 弁天島 広島県福山市", "北海道", "泊村"))
        #expect(!mentions("弁天島", "北海道", "泊村"))
    }

    @Test func 似た文字の並びを別の地名と取り違えない() {
        #expect(!mentions("八坂神社 東京都", "京都府", "京都市東山区"))
        #expect(mentions("八坂神社 京都の夏", "京都府", "京都市東山区"))
        #expect(!mentions("premier view", "三重県", "津市"))
        #expect(mentions("castle in tsu, mie", "三重県", "津市"))
    }

    private func mentions(_ text: String, _ prefecture: String, _ municipality: String) -> Bool {
        WikimediaPhotoArea.isMentioned(in: text, prefectureName: prefecture, municipalityName: municipality)
    }
}
