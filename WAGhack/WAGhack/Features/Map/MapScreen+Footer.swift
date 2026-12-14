import MapKit
import SwiftData
import SwiftUI

extension MapScreen {
    var footer: some View {
        MapCurrentPlaceCard(
            // 記録中・更新済みの間は、currentVisitの差し替えや@Queryへの反映のタイミングに左右されず
            // ボタン自体を残し、押したボタンの状態遷移を最後まで見届けられるようにする。
            isVisited: isCurrentPlaceVisited || rerecordButtonPhase != .idle,
            statusText: viewModel.statusText,
            errorMessage: viewModel.errorMessage,
            recordButtonPhase: rerecordButtonPhase,
            latestPlace: savedPlaces.first,
            save: handleRerecordTap,
            refresh: refreshLocation,
            showRecords: {
                sheets.sheetPath = []
                presentSheet(at: .large)
            },
            showSettings: { sheets.isSettingsPresented = true }
        )
        .padding(.horizontal, 16)
        .padding(.bottom, Self.footerBottomPadding)
        .onGeometryChange(for: CGFloat.self) { proxy in
            proxy.size.height
        } action: { height in
            camera.footerHeight = height
        }
        // 儀式・誘い・設定のシートは、フッターを出している間(「日本」の儀式の後)にしか出ないため、フッターに付ける。
        // 旅の記録のシートを開いている間は出さない(`handlePrefectureVisitChange`などの判定)ので、提示が重ならない。
        .sheet(isPresented: $sheets.isSettingsPresented, onDismiss: {
            // 設定を開いている間は儀式・誘いのシートの表示を見送っているため、閉じた直後に改めて提示し直す
            // (シートを折りたたんだ時の`handleExpansionChange`と同じ回収)。
            handlePrefectureVisitChange()
            handleMunicipalityVisitChange()
        }) {
            SettingsScreen()
        }
        .sheet(isPresented: $ceremony.isPrefectureIntroPresented) {
            PrefectureFirstVisitSheet(
                prefectureName: viewModel.currentVisit?.municipality.prefectureName ?? "",
                confirm: confirmPrefectureVisit
            )
            .measuredSheetHeight($ceremony.prefectureIntroHeight)
            .presentationBackground(Pop.paper)
            // ボタン(confirm)以外では閉じられないようにする。ドラッグで動かせる見た目も紛らわしいので消す。
            .interactiveDismissDisabled()
        }
        .sheet(isPresented: $ceremony.isMunicipalityInvitationPresented) {
            // measuredSheetHeightは`if let`などの分岐の内側ではなく、必ずシート内容の最上位(Group)に
            // 付ける。分岐の内側に付けると、初回の高さは反映されるが画像が届いた後の高さ更新が
            // 提示側に伝わらず、ボタンが見切れたままになる(定義箇所のコメント参照)。
            Group {
                if let municipality = viewModel.currentVisit?.municipality {
                    MunicipalityFirstVisitSheet(
                        mode: .invitation(municipality: municipality, save: {
                            ceremony.isMunicipalityInvitationPresented = false
                            handleSaveTap()
                        }),
                        dismiss: { ceremony.isMunicipalityInvitationPresented = false },
                        showDetail: {
                            ceremony.isMunicipalityInvitationPresented = false
                            showMunicipalityDetailAfterCeremony(municipality)
                        }
                    )
                }
            }
            .measuredSheetHeight($ceremony.municipalityInvitationHeight)
            .presentationBackground(Pop.paper)
            // 記録する/みどころを見る、以外では閉じられないようにする。この誘いシートが
            // 未訪問の場所を記録する唯一の入口なので、スワイプで取りこぼせないようにする。
            .interactiveDismissDisabled()
        }
        .sheet(isPresented: $ceremony.isMunicipalityCelebrationPresented, onDismiss: {
            // 「みどころを見る」で詳細へ進んだ場合(sheetPathが積まれている)は、読んでいる最中に割り込まない。
            // その場合の案内は次の初訪問のお祝いの後に回る。
            if sheets.sheetPath.isEmpty {
                onFirstVisitCelebrationFinished(savedPlaces.lazy.filter { $0.municipality != nil }.count)
            }
        }) {
            // 誘いシートと同じ理由で、measuredSheetHeightは`if let`の外(Group)に付ける。
            Group {
                if let result = viewModel.result {
                    MunicipalityFirstVisitSheet(
                        mode: .celebration(
                            result: result,
                            municipality: viewModel.currentVisit?.municipality,
                            designatedCity: result.firstDesignatedCityCode.flatMap { code in
                                municipalities.first { $0.code == code }
                            }
                        ),
                        dismiss: { ceremony.isMunicipalityCelebrationPresented = false },
                        showDetail: {
                            ceremony.isMunicipalityCelebrationPresented = false
                            if let municipality = viewModel.currentVisit?.municipality {
                                showMunicipalityDetailAfterCeremony(municipality)
                            }
                        }
                    )
                }
            }
            .measuredSheetHeight($ceremony.municipalityCelebrationHeight)
            .presentationBackground(Pop.paper)
        }
    }
}

/// Wikipedia画像のように非同期で後から差し込まれる要素があるシートを、実測した高さに追従させる。
///
/// **必ずシート内容の最上位に付けること。** `if let` などの条件分岐の中身にだけ付けると、初回の
/// 高さは反映されても、分岐後の再計測が`.presentationDetents`側に伝わらなくなり、画像到着後も
/// シートが育たずボタンが見切れたままになる(公式ドキュメントに記載のない挙動)。
private struct MeasuredSheetHeight: ViewModifier {
    @Binding var height: CGFloat

    func body(content: Content) -> some View {
        content
            .fixedSize(horizontal: false, vertical: true)
            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height = $0 }
            .presentationDetents([.height(height)])
    }
}

private extension View {
    func measuredSheetHeight(_ height: Binding<CGFloat>) -> some View {
        modifier(MeasuredSheetHeight(height: height))
    }
}
