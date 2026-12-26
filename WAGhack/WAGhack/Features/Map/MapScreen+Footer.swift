import MapKit
import SwiftData
import SwiftUI

extension MapScreen {
    private var currentPlaceControls: some View {
        MapCurrentPlaceCard(
            locationIssue: viewModel.locationIssue,
            deferredTown: matchesTravelTown ? deferredMunicipality?.municipalityName : nil,
            resumeVisit: resumeCurrentVisit,
            // 記録中・更新済みの間は、currentVisitの差し替えや@Queryへの反映のタイミングに左右されず
            // ボタン自体を残し、押したボタンの状態遷移を最後まで見届けられるようにする。
            isVisited: (matchesTravelTown && isCurrentPlaceVisited) || rerecordButtonPhase != .idle,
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
    }

    var footer: some View {
        VStack(spacing: 10) {
            if let travel = mapTravel, travel.place?.guide != nil, viewModel.locationIssue == nil {
                MapTripReading(travel: travel, compact: deferredMunicipality != nil || camera.mapHeight < 700) { code in
                    openTripTown(code, detent: .large, showsLegend: travel.place?.guide?.showsLegend == true)
                }
            }
            currentPlaceControls
        }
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
            if openTravelDetailIfReady() { return }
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
                townName: viewModel.currentVisit?.municipality.municipalityName ?? "",
                recordTown: recordFirstTown,
                confirm: confirmPrefectureVisit,
                deferVisit: deferCurrentVisit,
                height: $ceremony.prefectureIntroHeight
            )
            .sheetHeight($ceremony.prefectureIntroHeight)
            .presentationBackground(Pop.paper)
            // 見送るときは明示的なボタンで街のコードを記憶する。
            .interactiveDismissDisabled()
        }
        .sheet(isPresented: $ceremony.isMunicipalityInvitationPresented) {
            // sheetHeightは`if let`などの分岐の内側ではなく、必ずシート内容の最上位(Group)に
            // 付ける。分岐の内側に付けると、初回の高さは反映されるが画像が届いた後の高さ更新が
            // 提示側に伝わらない(定義箇所のコメント参照)。
            Group {
                if let municipality = viewModel.currentVisit?.municipality {
                    MunicipalityFirstVisitSheet(
                        mode: .invitation(municipality: municipality, save: {
                            ceremony.isMunicipalityInvitationPresented = false
                            handleSaveTap()
                        }),
                        dismiss: deferCurrentVisit,
                        showDetail: {
                            ceremony.isMunicipalityInvitationPresented = false
                            showMunicipalityDetailAfterCeremony(municipality)
                        },
                        height: $ceremony.municipalityInvitationHeight
                    )
                }
            }
            .sheetHeight($ceremony.municipalityInvitationHeight)
            .presentationBackground(Pop.paper)
            // 「今は記録しない」でのみ見送りを記憶し、閉じた後に地図へ再開ボタンを出す。
            .interactiveDismissDisabled()
        }
        .sheet(isPresented: $ceremony.isMunicipalityCelebrationPresented, onDismiss: {
            // 「みどころを見る」で詳細へ進んだ場合(sheetPathが積まれている)は、読んでいる最中に割り込まない。
            // その場合の案内は次の初訪問のお祝いの後に回る。
            if sheets.sheetPath.isEmpty {
                onFirstVisitCelebrationFinished()
                // 通知の案内が開けば地図が非アクティブになり、評価の依頼は次の初訪問に回る。
                reviewRequestGate.firstVisitCelebrationDidFinish(
                    visitedMunicipalityCount: savedPlaces.lazy.filter { $0.municipality != nil }.count
                )
            }
        }) {
            // 誘いシートと同じ理由で、sheetHeightは`if let`の外(Group)に付ける。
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
                        },
                        height: $ceremony.municipalityCelebrationHeight
                    )
                }
            }
            .environment(silhouetteStore)
            .sheetHeight($ceremony.municipalityCelebrationHeight)
            .presentationBackground(Pop.paper)
        }
    }
}

/// Wikipedia画像のように非同期で後から差し込まれる要素があるシートを、`FirstVisitSheetLayout`が測った高さに追従させる。
///
/// **必ずシート内容の最上位に付けること。** `if let` などの条件分岐の中身にだけ付けると、初回の
/// 高さは反映されても、分岐後の再計測が`.presentationDetents`側に伝わらなくなり、画像到着後も
/// シートが育たない(公式ドキュメントに記載のない挙動)。
private struct MeasuredSheetHeight: ViewModifier {
    @Binding var height: CGFloat

    func body(content: Content) -> some View {
        content
            .presentationDetents([.height(height)])
            // 横の幅が広い画面(iPhone Duoを開いた内側・iPad)では高さの段が効かず、フォームの大きさで出る。
            // 中身の高さに合わせないと、横長の内側の画面では下の操作が画面の外に切れる。中身はスクロールなので
            // そのままでは理想の高さが決まらない。測った高さを理想の高さとして渡す(狭い画面では段が優先され、使われない)。
            .frame(idealHeight: height > 0 ? height : nil)
            .presentationSizing(.form.fitted(horizontal: false, vertical: true))
    }
}

private extension View {
    func sheetHeight(_ height: Binding<CGFloat>) -> some View {
        modifier(MeasuredSheetHeight(height: height))
    }
}
