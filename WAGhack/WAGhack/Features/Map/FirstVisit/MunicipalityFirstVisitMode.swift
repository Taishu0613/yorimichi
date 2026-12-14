/// 市区町村の案内に渡された情報だけから、表示内容と選べる操作を決める。
enum MunicipalityFirstVisitMode {
    /// 記録前。まだ訪問済みではない現在地に出会った瞬間に、記録を後押しする。
    case invitation(municipality: Municipality, save: () -> Void)
    /// 記録後。保存が完了した結果を祝う。都道府県情報が無い場合(区が特定できない等)はmunicipalityがnilになりうる。
    /// designatedCityは、この記録で初めて訪れた政令指定都市(区の記録で市も訪問済みになった)。
    case celebration(result: MapVisitResult, municipality: Municipality?, designatedCity: Municipality? = nil)

    var isMilestone: Bool {
        guard case .celebration(let result, _, _) = self else { return false }
        return result.milestone != nil
    }

    var municipality: Municipality? {
        switch self {
        case .invitation(let municipality, _): municipality
        case .celebration(_, let municipality, _): municipality
        }
    }

    var designatedCity: Municipality? {
        guard case .celebration(_, _, let designatedCity) = self else { return nil }
        return designatedCity
    }

    /// 「みどころを見る」(図鑑への入口)は記録後(celebration)だけで見せる。記録前は図鑑のページがまだ無く、
    /// みどころ・怪奇・都市伝説はシートの中のカード(`InvitationTriviaPager`)で見せる。
    var showsDetailLink: Bool {
        guard case .celebration = self else { return false }
        return municipality != nil
    }

    /// 記録後に見せる初訪問のカードと、それを押して開くシェア画面の材料。シェア画面は初訪問のカードを選んで開き、
    /// 豆知識・県・全国にも切り替えられる。記録前や市区町村が分からないときはnilでカードを出さない。
    var shareSubject: MunicipalityShareSubject? {
        guard case .celebration(let result, let municipality?, _) = self, result.isFirstVisit else { return nil }
        let target = ShareMunicipalityTarget(
            code: municipality.code, name: municipality.municipalityName, prefectureName: municipality.prefectureName
        )
        return MunicipalityShareSubject(target: target, isVisited: true, municipality: municipality, firstVisitDate: result.recordedAt)
    }

    var title: String {
        switch self {
        case .invitation: "初めての街です！"
        case .celebration(let result, _, _): result.title
        }
    }

    var subtitle: String {
        switch self {
        case .invitation(let municipality, _):
            "\(municipality.municipalityName)は、あなたが初めて訪れた街。図鑑の1ページを増やそう"
        case .celebration(let result, _, _):
            if let milestone = result.milestone {
                "市区町村の踏破率が\(milestone)%を超えました。この調子で日本を制覇しましょう"
            } else {
                "\(result.municipalityName)を旅の記録に加えました。みどころは記録一覧から確認できます"
            }
        }
    }
}
