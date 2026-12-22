import SwiftUI

enum TutorialPage: Int, CaseIterable {
    case welcome
    case record
    case location

    var backgroundColor: Color {
        self == .welcome ? Pop.night : Pop.paper
    }

    var title: String {
        switch self {
        case .welcome: "いつもの道も、旅になる。"
        case .record: "最初の街を記録しよう"
        case .location: "今いる街を見つけるために"
        }
    }

    var symbol: String {
        switch self {
        case .welcome: "moon.stars.fill"
        case .record: "map.fill"
        case .location: "location.fill"
        }
    }
}

struct TutorialPageContent: View {
    let page: TutorialPage

    var body: some View {
        ScrollView {
            VStack(spacing: 24) {
                Image(systemName: page.symbol)
                    .font(.system(size: 64))
                    .foregroundStyle(page == .welcome ? Pop.yellow : Pop.theme)
                    .accessibilityHidden(true)
                Text(page.title)
                    .font(.system(.title, design: page == .welcome ? .serif : .default).bold())
                    .accessibilityAddTraits(.isHeader)
                switch page {
                case .welcome:
                    Text("ひと駅先の商店街。\n海へ続く坂道。\n\n訪れた街を記録するたび、\n日本地図があなたの色に染まります。")
                        .font(.system(.title3, design: .serif))
                case .record:
                    VStack(alignment: .leading, spacing: 16) {
                        step(1, "「日本を記録する」をタップ")
                        step(2, "今いる街の名前を確認")
                        step(3, "街を記録すると、都道府県も訪問済みに")
                    }
                    .multilineTextAlignment(.leading)
                    .padding(20)
                    .popCard()
                    Text("記録した街のみどころは、あとから図鑑でも楽しめます。")
                case .location:
                    Text("よりみちは、今いる都道府県と市区町村を調べるために位置情報を使います。")
                    Text("確認が表示されたら、アプリの使用中に位置情報の利用を許可すると、今いる街を記録できます。")
                }
            }
            .multilineTextAlignment(.center)
            .foregroundStyle(page == .welcome ? Pop.onNight : Pop.ink)
            .frame(maxWidth: 460)
            .padding(24)
            .frame(maxWidth: .infinity)
        }
        .defaultScrollAnchor(.center, for: .alignment)
        .background(page.backgroundColor)
    }

    private func step(_ number: Int, _ text: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Text("\(number)")
                .font(.headline)
                .foregroundStyle(Pop.inkOnAccent)
                .padding(8)
                .background(Pop.themeSoft, in: Circle())
            Text(text)
        }
        .accessibilityElement(children: .combine)
    }
}
