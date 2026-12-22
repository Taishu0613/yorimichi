import SwiftUI

/// 位置情報の要求は初回案内が終わった後のMapScreenに任せる。設定からの再読では既読状態を変更しない。
struct TutorialScreen: View {
    var isReplay = false
    let onFinish: () -> Void

    @State private var page = TutorialPage.welcome
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Spacer()
                if isReplay {
                    Button("閉じる", action: onFinish)
                } else if page != .location {
                    // 説明を飛ばしても、位置情報の用途だけは許可ダイアログより先に伝える。
                    Button("スキップ") { move(to: .location) }
                }
            }
            .buttonStyle(.glass)
            .frame(minHeight: 44)
            .padding(.horizontal)
            .environment(\.colorScheme, page == .welcome ? .dark : colorScheme)

            TabView(selection: $page) {
                ForEach(TutorialPage.allCases, id: \.self) { item in
                    TutorialPageContent(page: item).tag(item)
                }
            }
            .tabViewStyle(.page(indexDisplayMode: .never))

            VStack(spacing: 14) {
                HStack(spacing: 8) {
                    ForEach(TutorialPage.allCases, id: \.self) { item in
                        Circle()
                            .fill(page == item ? Pop.ink : Pop.muted.opacity(0.4))
                            .frame(width: 7, height: 7)
                    }
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("\(TutorialPage.allCases.count)ページ中\(page.rawValue + 1)ページ")

                Button {
                    if let next = TutorialPage(rawValue: page.rawValue + 1) {
                        move(to: next)
                    } else {
                        onFinish()
                    }
                } label: {
                    Text(buttonTitle).frame(maxWidth: .infinity)
                }
                .popPrimaryButton()
            }
            .padding(.vertical, 16)
            .padding(.horizontal, 32)
            .background(Pop.paper.ignoresSafeArea(edges: .bottom))
        }
        .background(page.backgroundColor.ignoresSafeArea())
    }

    @Environment(\.colorScheme) private var colorScheme

    private var buttonTitle: String {
        guard page == .location else { return "次へ" }
        return isReplay ? "閉じる" : "はじめる"
    }

    private func move(to destination: TutorialPage) {
        withAnimation(reduceMotion ? nil : .default) { page = destination }
    }
}

#Preview {
    TutorialScreen(onFinish: {})
}
