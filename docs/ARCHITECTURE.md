# よりみち 調査の入口
2026-12-14 / 1.8.3。アプリは WAGhack/WAGhack、単体テストは WAGhack/WAGhackTests。まず下表から入口を選び、型名の参照をたどる。過去の経緯は [README](../README.md) の該当見出しを参照。

| 症状 | 入口 → 実装 | 関連テスト |
|---|---|---|
| 起動・同期 | WAGhackApp → ContentView → Services/MunicipalityMasterImporter と MunicipalityMasterStore | MunicipalityMasterSyncGateTests、WAGhackTests |
| Apple Watch | WristSession → WCSession → WristBridge（StoreKit再確認・境界・SwiftData）→ WristFacts / WristJourney → WristDetail。MapVisitRecorderが保存する初回日時・回数はVisitBackupの任意項目。TravelModeStoreから旅行IDを渡し、通知閲覧には付けない。iPhoneの旅行・初訪問判定 → applicationContext → Watchの共有キーチェーン → WatchFace。通知のwristTownは受信日時と一緒に別途照会し文字盤を変更しない | WristTests |
| 県境の通知 | TravelModeStore → BorderCrossing → BorderNotice → iPhoneまたはWatch | BorderTests |
| 高速移動時の旅行 | NewMunicipalityAlertMonitor（大幅な位置変化）/ 前面の測位 → TravelAutomation → TravelAutomationPolicy → TravelModeStore / 開始通知（タップ時の完了処理はMainActor） | TravelAutomationPolicyTests |
| 旅行モードのタップ | TravelWidget → TravelShared/TravelDetailLink → MapScreen.onOpenURL → MapSheetState.arrival（待つ・記録の誘い・詳細の判定）→ MapScreen+Navigation → MunicipalityDetailScreen | TravelDetailLinkTests、MapSheetRouteTests |
| 旅行モードのリンク | yorimichi-travel://trip（App Storeのアプリ内イベントに登録。変えない）→ MapScreen.onOpenURL → MapSheetState.isTripGuidePending → MapTripControl が「旅行を開始」の操作を見せる。旅行は始めない | TravelDetailLinkTests |
| 地図の旅行操作 | MapScreen → MapTripControl・MapTripReading・MapTripBadge → TravelModeStore。街が変わると3秒間標識を表示。「旅行中」で再表示。ロック画面と同じGuideを使い、本文からは直接詳細を開く | TravelModeTests、BorderTests、TravelDetailLinkTests |
| 旅行モード | SettingsScreen → TravelModeSection → TravelModeStore（WAGhackApp所有）→ AlertBoundaryLookup・TravelGuide（保存時にも再計算）→ TravelShared/TravelAttributes → TravelShared/TravelHighlight。TravelLegendIntent → TravelModeStore が図鑑の読み物（famousThingsTrivia／historyTrivia）を切替 | TravelModeTests、AlertBoundaryLookupTests |
| Siriの街案内・旅行操作 | WAGhackApp → AppDependencyManager（TravelModeStore・ModelContainer）→ VoiceIntents → VoiceLocation → AlertBoundaryLookup → Municipality。踏破率はVisitQuery、開始・終了はTravelModeStore | VoiceLocationTests、VisitQueryTests、TravelModeTests |
| Siri・ショートカット | WAGhackApp → AppDependencyManager（ModelContainer）→ Features/AppIntents（VisitedMunicipalityCountIntent・VisitSearchIntents）→ VisitQuery → ExplorationProgressCalculator | VisitCountQueryTests、VisitQueryTests、VisitPeriodTests、ExplorationProgressTests |
| 更新履歴・新着 | SettingsScreen → AppUpdate・UpdateHistoryScreen | AppUpdateTests |
| 初回案内・再読 | ContentView → TutorialGate → TutorialScreen、設定の SettingsScreen → TutorialScreen | TutorialGateTests |
| 慣れた頃の案内 | MapScreen の laterTips(開いた日2日目以降・3市区町村以上・1日1つ) → LaterTipGate → LaterTipPresentation → LaterTipCard。長押し(hiddenGestureLevel)・上へのスワイプ(MapScreen+LongPress)で済みにする。確認は起動引数 `-laterTips.force liftArea` | LaterTipGateTests |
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
| 初訪問の画像と星の演出 | FirstVisit/FirstVisitComponents.swift。誘い・お祝いのシートは同じファイルの FirstVisitSheetLayout で操作を下に留め、測った高さを MapScreen+Footer の sheetHeight へ渡す。画像取得の開始は各シート本体。市区町村の写真は「この街でできること」の上位3件(Shared/Exploration/TownSpotPhotos.swift)。名所の写真は、説明などの地名が別の場所を指すものを外す(WikimediaPhotoArea.swift) |

## 地図の一時状態
MapPresentationState.swift の3つの型を MapScreen が画面ごとに保持する。カメラ位置・表示範囲・移動待ちは MapViewportState、旅の記録の経路・高さ・設定表示は MapSheetState、初訪問と再訪の表示・演出待ちは MapVisitPresentation を確認する。横に広い画面(iPhone Duoの内側・iPadの横向き)では旅の記録をシートではなく地図の左の欄に出す。判定は MapSidePanelLayout、切り替えは MapSheetState.setUsesSidePanel。MapPresentationStateTests が切替時の動作を検証する。保存処理は MapVisitRecorder、位置取得は MapViewModel が担当する。

## 2.0 旅の記録とバッジ図鑑

SavedPlacesScreen は MapScreen の ExplorationSummary と SwiftData の記録日を RecordOrder で並べ、選択順を records.order に保持。図鑑は BadgeCollectionView(embedded: true) を初回選択時に生成。BadgeStore は初回集計後の獲得・昇格を badges.unread に保存し、BadgeDetailView で個別に既読化。地図バナーの消去とは独立。

RecordPrefectureRow は Shapes.xcassets の TravelShape（県別SVG）を旅行モードと共用する。VisitStamp は県ごとにLOD3（50m）の境界を読み、96pt基準に間引いて保持し、角を丸めず描く。

旅行中は AlertBoundaryLookup.travelLookup（候補合計768KiBまで）→ TravelBoundaryPolicy → TravelModeStore → 地図とライブアクティビティ。境界付近は精度80m以内で同じ街を1〜20秒間隔、15m以上離れた2点で確認。表示中の街と同じなら1点、まだ街を出していなければ止まったままの2点で確認する。表示変更後12秒は候補だけで再変更しない。確定した点はすぐ反映し、県境通知とWatchへの送信は確定時のみ。通知・自動記録の照合も同じ上限を使う。WristBridge と VoiceLocation は AlertBoundaryLookup.currentTown（同じ768KiB）で、確定した街だけを答える。

旅行中の標識と通知。設定からの開始・標識再表示・終了は TripHaptic を使用。地図は表示中の街、背景の BorderNotice は確定した街を参照。TripArrivals が初回と同じ街への往復を抑制し、県境と市区町村は1件に統合。初訪問との重複は同じ街で60秒抑え、初訪問が後なら BorderNotice.postFirstVisit が旅行の通知と置き換える。音は BorderNotice.rings が県境と未記録の街に限る。TripLimitNotice は8時間の時間制限による終了を知らせ、タップは TravelAutomation が受けて旅行を始め直す。

TripHaptic.playbackFinished は Core Haptics の内部キューから直接呼ばれる。nonisolated と @Sendable を保ち、エンジンの参照と連打防止フラグの解除だけを MainActor で実行する。

地図での旅行開始は MapLongPressGesture → TripStartSwipe → TravelModeStore.start。押下中は TripHoldHaptic が連続振動し、解放・割込・画面消失時に停止。長押し後は認識器の位置を固定し、ボタンのみ指に追従。上48pt以上・左右48pt以内で68pt上の枠に吸着し、離すと開始。MapTripBadge は旅行中に最初の街が判明したときも標識を3秒間表示。アクセシビリティの決定操作と設定画面からも開始可能。短いタップ（TripStartSwipe.isTap）では開始せず、ボタンを跳ねさせて行き先の枠を1.6秒見せる。TravelCard はロック画面と展開したDynamic Islandで緑の道路標識を共用する。

TravelSignStyle は TravelModeStore が travel.signStyle に保存し、進行中の旅行の ContentState に反映する。地図の標識、ロック画面、展開した Dynamic Island で共有し、初期値は「よりみち」（TravelTownCard・TravelTownMap・TravelPalette。TravelShared に置き、設定の見本と地図の標識でも使う）。表示名のない旧版の旅行は高速道路風で続ける。駅名標の読みは市区町村マスタから取得する。

駅名標の帯と県の色は StationRegion が都道府県単位で決定。読みは StationRomanization で変換し、TravelAttributes.ContentState が同じ旅行で直前に表示した別の市区町村名を1件だけ保持する。位置や訪問履歴は追加保存しない。

VisitPinPolicy は市区町村表示で区境が見えるときだけ政令市の区別ピンを展開。広域・都道府県表示では市ごとに選択中、次に保存日時の新しい記録を代表に使う。東京23区や保存・集計は変更しない。

旅行モードの TravelWidget はロック画面と展開時だけ県を拡大。TravelHighlight の headerOffset は市区町村の外接矩形の中心（小さな街では丸印）を枠の中央に合わせる。離島は右下の別枠に置き、県だけを不透明度62%にする。

駅名標の街名は地図・設定・ライブアクティビティともに街名とローマ字の2段。かなは変換と互換性のために保持し、画面には表示しない。

TravelHighlight のヘッダーでは県の輪郭だけを表示枠の周囲で徐々に透明にし、市の輪郭・現在地の点・離島別枠を後から重ねる。通常と最小の Island には適用しない。

駅名標では左端の正方形の中央に街を置き、県の右側を街名へ向かって薄くする。帯の左右はカード端まで伸ばし、ラベルだけに余白を取る。

展開したDynamic Islandは全体で160ptまでで、超えた分は下から切られる。「よりみち」は県・踏破率と記録の状態を、標識の2種は読み物の見出しと切り替えボタンをカメラの左右（leading・trailing）に置き、下段のカードを低く保つ。

駅名標の県の最大描画サイズはロック画面120pt、展開時のDynamic Islandは90pt。表示枠と帯の寸法は固定する。


## 旅行中の標識
TravelModeStore の TripCuePolicy は確定した街を TripArrivals で照合し、初回、同じ街、復帰前の古い測位と短時間の往復を除く。通知設定とは独立し、MapTripBadge が前面のときだけ、直前の標識から新しい標識へ切り替えて市区町村は1回、県境は2回の触覚を返す。未記録の表示は端末の訪問記録が基準。保存後に同じ街の isRecorded が変われば市の色を更新する。演出で測位や保存を増やさない。
TravelShared/TravelHighlight はアプリ内の標識とウィジェットで共用し、アプリでは Highlights フォルダから、ウィジェットでは同じファイルをバンドル直下から読み込む。ライブアクティビティは状態更新時の表示遷移のみ。
