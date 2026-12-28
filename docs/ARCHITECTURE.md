# よりみち 調査の入口
2026-12-14 / 1.8.3。アプリは WAGhack/WAGhack、単体テストは WAGhack/WAGhackTests。まず下表から入口を選び、型名の参照をたどる。過去の経緯は [README](../README.md) の該当見出しを参照。

| 症状 | 入口 → 実装 | 関連テスト |
|---|---|---|
| 起動・同期 | WAGhackApp → ContentView → Services/MunicipalityMasterImporter と MunicipalityMasterStore | MunicipalityMasterSyncGateTests、WAGhackTests |
| 更新履歴・新着 | SettingsScreen → AppUpdate・UpdateHistoryScreen | AppUpdateTests |
| 初回案内・再読 | ContentView → TutorialGate → TutorialScreen、設定の SettingsScreen → TutorialScreen | TutorialGateTests |
| レビュー | 初訪問のお祝い(MapScreen+Footer)・バッジの知らせを閉じた時(MapScreen+Progress)・シェア完了(MapScreen の completedShareCount) → ReviewRequestGate(5市区町村以上、前回から14日) → MapScreen の reviewRequest、SettingsScreen → App Store | ReviewRequestGateTests |
| 地図移動・長押し | Features/Map/MapScreen+MapLayer → MapScreen+Camera・MapScreen+LongPress → MunicipalityBoundaries/MunicipalityPuzzleStore → Data/BoundaryRepository | MunicipalityBoundaryTests、BoundaryFrameNetworkTests、BoundaryRenderingTests |
| 位置情報の再許可 | LocationService → MapViewModel.locationIssue → JapanFirstVisitSheet・MapCurrentPlaceCard → LocationAccessGuide、復帰時は MapScreen で再判定 | LocationAccessIssueTests |
| 見送り・再開 | MapScreen+Visits → MapVisitPresentation → MapScreen+Footer・MapCurrentPlaceCard | VisitExperienceTests |
| 訪問スタンプ | MapScreen+MapLayer → VisitMarkers・VisitStamp → SilhouetteMapStore、初訪問とSavedPlacesScreenで共用 | VisitExperienceTests |
| 削除確認 | SavedPlacesScreen・PrefectureExplorationScreen・TokyoSpecialWardsExplorationScreen → VisitDeletion → SavedPlacesStore | VisitExperienceTests |
| 現在地・記録 | MapViewModel → AddressResolver、MunicipalityMatcher → MapVisitRecorder | MapVisitRecorderTests |
| 旅の記録・踏破率 | Features/SavedPlaces → Shared/Exploration/ExplorationProgress | ExplorationProgressTests |
| 通知・自動記録 | 設定変更後の許可不足の注意は NewMunicipalityAlertMonitor.setMode・setAutoRecordEnabled → PermissionNoticeAlert。判定は Features/NewMunicipalityAlert → AlertCheckPolicy・AlertBoundaryLookup → Premium/PremiumStore、MapVisitRecorder | AlertBoundaryLookupTests、AlertCheckPolicyTests、NewMunicipalityAlertPolicyTests、AutoRecordTests |
| カード・動画 | Features/Share/Screens/ShareCardSheet → Services/ShareVideoExporter | ShareCardContentTests、ShareVideoExporterTests |
| バッジ | Features/Badges と MapScreen.refreshBadges | BadgeTests、HiddenGestureBadgeTests |

地図生成は [BoundaryData](../BoundaryData/README.md)、みどころの生成は [SpotMaster](../SpotMaster/README.md) を参照。生成物は別途準備する。Git管理のCSVと端末の訪問履歴を混同しない。

[データの流れ](DATA_FLOW.md) · [検証](TESTING.md) · [計測](PERFORMANCE.md) · [残課題](KNOWN_ISSUES.md)

## 地図画面を調べる順番
`Features/Map/MapScreen.swift` が入力・状態・画面の組み立てとタスクの開始終了を担当する。次に操作に対応するファイルを開く。

| 操作 | 入口と確認先 |
|---|---|
| 地図を動かす | MapScreen+MapLayer のカメラ通知 → MapScreen+Camera の範囲確定、MapAreaFocusGate |
| 長押し・上スワイプ | MapScreen+LongPress の handleMapLongPress → openDetail → MapSheetRoute.longPressRoutes |
| ピン選択・旅の記録・戻る | MapScreen+Navigation の handleSelectionChange と MapRecordsNavigation、MapSheetRouteTests |
| 設定・初訪問・再記録 | MapScreen+Footer の各ボタン → MapScreen+Visits → MapViewModel、MapVisitRecorderTests |
| 進捗・バッジ | MapProgressObserver → MapScreen+Progress の refreshSummary・refreshBadges → BadgeStore |

## 地図に重ねる表示と初訪問の案内
すべて `Features/Map/` 配下。地図上の操作は MapScreen+MapLayer、下部の操作は MapScreen+Footer から追う。

| 確認したいこと | 表示と判定の所在 |
|---|---|
| 踏破率の切り替え | MapProgressHeader.swift の MapProgressPage と page バインディング。保存済みの rawValue を維持する |
| 現在地ラベル、ピン表示、地図スタイル | MapOverlayControls.swift |
| 位置取得中・失敗、再記録、設定 | MapCurrentPlaceCard.swift。再記録後にピンの上に出る表示は MapRerecordCallout.swift |
| 初訪問の表示順と確定 | MapScreen+Visits → FirstVisit/ の JapanFirstVisitSheet、PrefectureFirstVisitSheet、MunicipalityFirstVisitSheet |
| 市区町村の案内・詳細ボタン・共有対象 | FirstVisit/MunicipalityFirstVisitMode.swift と MunicipalityFirstVisitModeTests |
| 初訪問の画像と星の演出 | FirstVisit/FirstVisitComponents.swift。画像取得の開始は各シート本体 |

## 地図の一時状態
MapPresentationState.swift の3つの型を MapScreen が画面ごとに保持する。カメラ位置・表示範囲・移動待ちは MapViewportState、旅の記録の経路・高さ・設定表示は MapSheetState、初訪問と再訪の表示・演出待ちは MapVisitPresentation を確認する。MapPresentationStateTests が切替時の動作を検証する。保存処理は MapVisitRecorder、位置取得は MapViewModel が担当する。
