import Testing
@testable import WAGhack

struct StationRomanizationTests {
    @Test func 読みと行政区分を駅名標用に整える() {
        #expect(StationRomanization.name("千代田区", kana: "ちよだく") == "Chiyoda-ku")
        #expect(StationRomanization.name("中央区", kana: "ちゅうおうく") == "Chūō-ku")
        #expect(StationRomanization.name("名古屋市中区", kana: "なごやしなかく") == "Nagoya-shi Naka-ku")
        #expect(StationRomanization.name("広島市西区", kana: "ひろしましにしく") == "Hiroshima-shi Nishi-ku")
        #expect(StationRomanization.name("大洗町", kana: "おおあらいまち") == "Ōarai-machi")
        #expect(StationRomanization.name("恩納村", kana: "おんなそん") == "Onna-son")
        #expect(StationRomanization.name("鎌倉市", kana: nil) == nil)
        #expect(StationRomanization.name("沼津市", kana: "ぬまづし") == "Numazu-shi")
        #expect(StationRomanization.name("小千谷市", kana: "おぢやし") == "Ojiya-shi")
        #expect(StationRomanization.name("横浜市都筑区", kana: "よこはましつづきく") == "Yokohama-shi Tsuzuki-ku")
        #expect(StationRomanization.name("妙高市", kana: "みょうこうし") == "Myōkō-shi")
        #expect(StationRomanization.name("入善町", kana: "にゅうぜんまち") == "Nyūzen-machi")
    }
}
