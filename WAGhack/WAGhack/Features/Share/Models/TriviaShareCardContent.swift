import Foundation

/// 豆知識のシェア用カードに載せるもの。市区町村の形と名前に、「みどころ」「怪奇・都市伝説」「スポット」の
/// どれか1つを添える(「この街でできること」は1.8.0 (13)でシェア画面では「スポット」と呼ぶことにした)。「行った自慢」ではなく話のネタとして、旅をしていない人にも届くカードにする。
///
/// 訪問日時や場所は載せない。1.8.0 (18)までの「訪問済み / まだ行ってない」の印も、(19)でやめた(県名だけを残す)。
struct TriviaShareCardContent: Equatable {
    enum Topic: Hashable {
        /// みどころ(マスタの「豆知識(有名なもの)」)。
        case highlights(String)
        /// 怪奇・都市伝説(マスタの「豆知識(歴史)」)。
        case legend(String)
        /// スポット(みどころのマスタの1件)。箱の見出しはスポット名そのもの、本文は行うことと説明(1.8.0 (13))。
        /// `action`・`detail`はマスタに無ければnil。
        case spot(name: String, action: String?, detail: String?)

        /// スポットの行うこと・説明を外した話題(「説明を表示」がオフのとき、1.8.0 (19))。スポット名だけが残る。スポット以外はそのまま。
        var withoutSpotDetail: Topic {
            guard case .spot(let name, _, _) = self else { return self }
            return .spot(name: name, action: nil, detail: nil)
        }
    }

    let municipalityName: String
    let prefectureName: String
    let topic: Topic

    /// 箱の見出し。スポットは「この街でできること」ではなく、スポット名そのもの(1.8.0 (13))。
    /// スポットの「カスタム」でスポット名が空のときは空(見出しを出さない、`hasTitle`)。
    var title: String {
        switch topic {
        case .highlights: "みどころ"
        case .legend: "怪奇・都市伝説"
        case .spot(let name, _, _): name
        }
    }

    /// 見出しを出すか。カスタムのスポット名が空なら出さない(「スポット名」のような仮の字をカードに出さないため、1.8.0 (18))。
    var hasTitle: Bool { !title.isEmpty }

    /// 共有シートの上に出す見出し。
    var shareTitle: String {
        hasTitle ? "\(municipalityName)の\(title)" : "\(municipalityName)のスポット"
    }

    /// 画像と一緒に共有する文。
    var shareText: String {
        let headline = switch topic {
        case .highlights, .legend: "\(municipalityName)の豆知識 #よりみち"
        case .spot(let name, _, _) where name.isEmpty: "\(municipalityName)のスポット #よりみち"
        case .spot(let name, _, _): "\(municipalityName)のスポット「\(name)」 #よりみち"
        }
        return "\(headline)\n\(ShareCardContent.appStoreURL.absoluteString)"
    }

    /// 都市伝説か。伝説や噂話なので、カードには「※諸説あり」を添える。
    var isLegend: Bool {
        if case .legend = topic { return true }
        return false
    }

    /// 都市伝説の無い街のマスタに入っている決まり文句。これはカードにしても話のネタにならないので、シェアを出さない。
    static let noLegendSuffix = "には、特に有名な怪談・都市伝説はありません。"

    /// 怪奇・都市伝説をシェアできるか。空欄と「特に有名な怪談・都市伝説はありません」はシェアしない。
    static func isShareableLegend(_ text: String) -> Bool {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        return !trimmed.isEmpty && !trimmed.hasSuffix(noLegendSuffix)
    }

    /// みどころをシェアできるか。空欄はシェアしない。
    static func isShareableHighlights(_ text: String) -> Bool {
        !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    /// スポットの1件を、カードの話題にする。行うことはマスタの行動の言葉(無ければ区分の言葉)、説明はおすすめの理由。
    static func spotTopic(_ spot: YorimichiSpot) -> Topic {
        .spot(name: spot.name, action: spot.displayAction, detail: spot.reason)
    }
}
