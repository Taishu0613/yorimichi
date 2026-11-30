import Foundation

/// テキスト内容「スポット」で載せるスポット(1.8.0 (18))。マスタのスポットの1件か、自分で書く「カスタム」。
///
/// 「共有時にスポットはカスタムを用意して、スポットと説明三十文字以内で設定できるようにしてほしい」との声から足した。
/// メニューではマスタのスポットの後ろ(いちばん最後)に「カスタム」を置く。
nonisolated enum ShareCardSpotChoice: Hashable {
    /// マスタのスポット(`MunicipalityShareSubject.spots`の添字)。
    case listed(index: Int)
    /// 自分で書いたスポット名と説明(`ShareCardCustomSpot`)。
    case custom

    /// 開いたときに選んでおく、マスタの最初のスポット。
    static let first: ShareCardSpotChoice = .listed(index: 0)

    /// 「説明を表示」(1.8.0 (19))を覚えておくキー。初めはオン。オフならカードにスポット名だけを載せる(マスタのスポットもカスタムも)。
    /// 値はUserDefaultsに残るので、キーは変えないこと。
    static let showsDetailStorageKey = "shareCardShowsSpotDetail"
}

/// 「カスタム」で自分で書くスポット名と説明(1.8.0 (18))。どちらも30文字まで。
///
/// 最後に書いたものを覚えておく(`nameStorageKey`・`detailStorageKey`)。街ごとには分けない(指示どおり、いちばん単純な形にした)。
/// 値はUserDefaultsに残るので、キーは変えないこと。
struct ShareCardCustomSpot: Hashable {
    var name: String
    var detail: String

    /// 入力できる文字数(スポット名・説明それぞれ)。
    static let maxLength = 30
    static let nameStorageKey = "shareCardCustomSpotName"
    static let detailStorageKey = "shareCardCustomSpotDetail"

    /// 入力欄の薄い例(プレースホルダー)。カードには載せない。
    static let namePlaceholder = "例：大須の古着屋めぐり"
    static let detailPlaceholder = "例：レトロな古着を探して1日歩き回った"

    /// 30文字を超えた分を落とす。入力欄が31文字目を受け付けないようにするのに使う。
    /// 文字は見た目の1字(書記素クラスタ)で数える(絵文字や濁点つきの字も1字)。
    static func limited(_ text: String) -> String {
        String(text.prefix(maxLength))
    }

    /// 入力欄の右に出す残りの文字数。
    static func remainingCount(of text: String) -> Int {
        max(maxLength - text.count, 0)
    }

    /// カードの話題。前後の空白だけの入力は空として扱い、空なら見出し(スポット名)・本文を載せない。
    var topic: TriviaShareCardContent.Topic {
        let trimmedName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedDetail = detail.trimmingCharacters(in: .whitespacesAndNewlines)
        return .spot(name: trimmedName, action: nil, detail: trimmedDetail.isEmpty ? nil : trimmedDetail)
    }
}
