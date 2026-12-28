import CoreLocation
import Foundation
import Observation
import os
import SwiftData
import UIKit
import UserNotifications

/// 記録が一度もない市区町村(または都道府県)に入ったら、アプリを閉じていてもローカル通知で知らせる。
/// どちらで知らせるかは`NewMunicipalityAlertMode`でユーザーが選ぶ。
///
/// 地図画面の移動中の判定(`MapViewModel.monitorMunicipalityChanges`)は前面にある間だけ動くため、
/// 裏ではCore Locationの「大幅な位置の変化」(significant-change location service)で起こしてもらう。
/// - 約500m以上の移動でしか届かず、GPSを常時動かさないので電池への負担が小さい。市区町村単位の判定には十分な粒度。
/// - アプリが終了していても、位置が変わればシステムが裏で起動し直してくれる。そのためには起動のたびに
///   監視を開始し直す必要があり、`WAGhackApp`の初期化で`startIfEnabled()`を呼ぶ。
/// - 裏で位置を受け取るには位置情報の「常に」許可が要る。「使用中のみ」では前面にある間しか届かない。
///
/// - ただし「大幅な位置の変化」はおおむね5分に1回までしか届かないため、時速40km以上(低電力モードでは80km以上)で動いている間だけは
///   GPSで位置を追い続け、届いた位置で区域を調べる(`HighSpeedTrackingPolicy`)。車・電車・新幹線で通り抜けた市区町村を取りこぼさないため。
///
/// 却下した案: `CLBackgroundActivitySession`+`CLLocationUpdate.liveUpdates`による常時追跡は、GPSを動かし続け
/// 電池を大きく使う割に、市区町村の判定には精度が過剰なため採らなかった。
///
/// 前面にある間は地図画面が自前の誘いシートを出すので通知は出さない(判定の履歴だけ進める)。
///
/// 有料機能「自動で記録」をオンにしていれば、通知するときに現在地の市区町村を記録まで済ませる(`AutoRecordPolicy`)。
/// 飛行機に乗っているらしいときは、通知も記録もしない(`FlightDetector`)。
@Observable
final class NewMunicipalityAlertMonitor: NSObject {
    enum Status: Equatable {
        case off
        case active
        /// 位置情報の許可をまだ確認していない(許可のダイアログに答える前)。
        case awaitingLocationPermission
        /// 位置情報が「使用中のみ」で、アプリを閉じている間は判定できない。
        case needsAlwaysLocation
        case locationDenied
        case notificationsDenied
    }

    private static let modeKey = "newMunicipalityAlert.mode"
    /// 市区町村のオン/オフしか無かった版の設定。読み替えたら消す。
    private static let legacyIsEnabledKey = "newMunicipalityAlert.isEnabled"
    /// 市区町村モードの履歴は、市区町村だけだった版と同じキーを使い続ける(出入りの記録を引き継ぐため)。
    private static let municipalityHistoryKey = "newMunicipalityAlert.history"
    private static let prefectureHistoryKey = "newMunicipalityAlert.prefectureHistory"
    private static let autoRecordKey = "autoRecord.isEnabled"
    private static let flightStateKey = "newMunicipalityAlert.flightState"
    /// 境界の近くで保留した位置の精度がこれより粗ければ、GPSで測り直す(m)。Wi-Fiの位置(65m前後)は測り直し、
    /// GPSの位置(5〜20m)はそれ以上良くならないので測り直さない。
    static let borderRetryAccuracy: CLLocationAccuracy = 30
    /// ユーザーが選んだモード。端末ごとの設定なのでUserDefaultsに保存する。
    private(set) var mode: NewMunicipalityAlertMode
    private(set) var locationAuthorization: CLAuthorizationStatus
    private(set) var notificationAuthorization: UNAuthorizationStatus = .notDetermined
    /// 有料機能「自動で記録」のスイッチ。実際に動くのは有料機能を解放していて、通知のモードがオフでない間だけ。
    /// 解放が切れても(サブスクリプションの期限切れなど)スイッチは残し、買い直したら元どおり動くようにする。
    private(set) var isAutoRecordEnabled: Bool

    @ObservationIgnored private let locationManager = CLLocationManager()
    @ObservationIgnored private let modelContainer: ModelContainer
    @ObservationIgnored private let premiumStore: PremiumStore
    @ObservationIgnored private let userDefaults: UserDefaults
    @ObservationIgnored private let logger = Logger(subsystem: "com.wakasugi.yorimichi", category: "NewMunicipalityAlert")
    @ObservationIgnored private var pendingLocation = AlertLocationBuffer()
    @ObservationIgnored private var isChecking = false
    /// オフにしてすぐ同じモードへ戻した場合も、切り替え前の位置判定を破棄する。
    @ObservationIgnored private var modeRevision = 0
    @ObservationIgnored private var backgroundTaskID: UIBackgroundTaskIdentifier = .invalid
    /// 粗い位置の代わりに精度の良い位置を1回だけ求めている間、元の粗い位置を持つ(取れなかった時に使う)。
    @ObservationIgnored private var coarseLocationAwaitingPrecision: CLLocation?
    @ObservationIgnored private var precisionBackgroundTaskID: UIBackgroundTaskIdentifier = .invalid
    /// 速く動いている間、GPSで位置を追い続けているか。
    @ObservationIgnored private var isHighSpeedTracking = false
    @ObservationIgnored private var lastFastAt: Date?
    @ObservationIgnored private let boundaries = AlertBoundaryLookup()
    @ObservationIgnored private var checks = AlertCheckPolicy()
    @ObservationIgnored private var pendingRecord: AlertRecordRetry?

    var isEnabled: Bool { mode != .off }

    var status: Status {
        guard isEnabled else { return .off }
        if notificationAuthorization == .denied { return .notificationsDenied }
        switch locationAuthorization {
        case .authorizedAlways: return .active
        case .authorizedWhenInUse: return .needsAlwaysLocation
        case .denied, .restricted: return .locationDenied
        case .notDetermined: return .awaitingLocationPermission
        @unknown default: return .needsAlwaysLocation
        }
    }

    /// CLLocationManagerは生成したスレッドのRunLoopへdelegateを呼ぶため、メインスレッドで生成すること
    /// (このクラスはMainActorに隔離されている)。
    init(modelContainer: ModelContainer, premiumStore: PremiumStore, userDefaults: UserDefaults = .standard) {
        self.modelContainer = modelContainer
        self.premiumStore = premiumStore
        self.userDefaults = userDefaults
        mode = Self.loadMode(from: userDefaults)
        isAutoRecordEnabled = userDefaults.bool(forKey: Self.autoRecordKey)
        locationAuthorization = locationManager.authorizationStatus
        super.init()
        locationManager.delegate = self
        NotificationCenter.default.addObserver(self, selector: #selector(clearBoundaries),
                                               name: UIApplication.didReceiveMemoryWarningNotification, object: nil)
    }

    @ObservationIgnored weak var wrist: WristBridge?
    @ObservationIgnored weak var travelNotices: BorderNotice?
    @ObservationIgnored private weak var travelObserver: TravelAutomation?

    func setTravelObserver(_ observer: TravelAutomation?) {
        guard travelObserver !== observer else { return }
        travelObserver = observer
        if observer == nil && !isEnabled {
            locationManager.stopMonitoringSignificantLocationChanges()
        } else {
            startIfEnabled()
        }
    }

    @objc private func clearBoundaries() {
        Task { await boundaries.clear() }
    }

    /// オンになっていて許可もあれば監視を始める。裏で起動し直された場合も位置を受け取れるよう、起動直後に呼ぶこと。
    func startIfEnabled() {
        guard isEnabled || travelObserver != nil, CLLocationManager.significantLocationChangeMonitoringAvailable() else { return }
        switch locationManager.authorizationStatus {
        case .authorizedAlways, .authorizedWhenInUse:
            locationManager.startMonitoringSignificantLocationChanges()
        default:
            break
        }
    }

    /// 設定を変えた直後に出す注意。許可を求め終えても、機能が動くのに足りない許可が残っているときに使う。
    /// 脚注だけでは読み飛ばされ、「常に」でないまま通知・自動記録が届かないと思われていたため(1.8.5)。
    enum PermissionNotice: Equatable {
        /// 位置情報が「使用中のみ」。前面にある間しか判定できない。
        case needsAlwaysLocation
        case locationDenied
        case notificationsDenied
    }

    /// 今の許可で足りないもの。自動記録は通知の許可が無くても記録できるので、位置情報だけを見る。
    func permissionNotice(includingNotifications: Bool) -> PermissionNotice? {
        if includingNotifications, notificationAuthorization == .denied { return .notificationsDenied }
        switch locationAuthorization {
        case .authorizedAlways, .notDetermined: return nil
        case .authorizedWhenInUse: return .needsAlwaysLocation
        case .denied, .restricted: return .locationDenied
        @unknown default: return .needsAlwaysLocation
        }
    }

    /// 設定の選択・お知らせのボタンから呼ぶ。オンにしたときは、通知と位置情報(「常に」)の許可をこの時点で求める。
    /// 何のための許可かが分かる操作の直後に求めるため、起動時には求めない。
    /// 返すタスクは、許可を求め終えた時点で足りない許可を返す(注意を出す画面だけが待つ)。
    @discardableResult
    func setMode(_ mode: NewMunicipalityAlertMode) -> Task<PermissionNotice?, Never>? {
        if self.mode != mode {
            modeRevision += 1
            checks = AlertCheckPolicy()
            pendingRecord = nil
            clearBoundaries()
            pendingLocation = AlertLocationBuffer()
            finishPreciseLocationRequest()
        }
        let revision = modeRevision
        self.mode = mode
        userDefaults.set(mode.rawValue, forKey: Self.modeKey)
        guard isEnabled else {
            if travelObserver == nil { locationManager.stopMonitoringSignificantLocationChanges() }
            stopHighSpeedTracking()
            return nil
        }
        return Task {
            guard revision == modeRevision else { return nil }
            await requestNotificationAuthorization()
            guard revision == modeRevision else { return nil }
            await requestAlwaysLocationAndWait()
            guard revision == modeRevision else { return nil }
            return permissionNotice(includingNotifications: true)
        }
    }

    /// 「自動で記録」の設定から呼ぶ。有料機能を解放しているかは、記録する直前に確かめる。
    /// オンにしたときに返すタスクは、`setMode`と同じく足りない許可を返す(位置情報のみ)。
    @discardableResult
    func setAutoRecordEnabled(_ isEnabled: Bool) -> Task<PermissionNotice?, Never>? {
        if !isEnabled { pendingRecord = nil }
        isAutoRecordEnabled = isEnabled
        userDefaults.set(isEnabled, forKey: Self.autoRecordKey)
        // 通知がオフの間は動かない機能なので、許可は通知をオンにしたときに求める。
        guard isEnabled, self.isEnabled else { return nil }
        let revision = modeRevision
        return Task {
            await requestAlwaysLocationAndWait()
            guard revision == modeRevision else { return nil }
            return permissionNotice(includingNotifications: false)
        }
    }

    /// 未確認・「使用中のみ」なら「常に」を求め、OSの確認に答え終わるまで待つ。
    /// 「使用中のみ」からの格上げの確認はOSが1回しか出さず、断られた後は何も表示されないため、
    /// その場合は呼んでもすぐ戻り、注意(`PermissionNotice`)と脚注で設定アプリへ案内する。
    private func requestAlwaysLocationAndWait() async {
        let before = locationManager.authorizationStatus
        guard before == .notDetermined || before == .authorizedWhenInUse else {
            startIfEnabled()
            return
        }
        locationManager.requestAlwaysAuthorization()
        startIfEnabled()
        // 確認が出ている間はアプリが非アクティブになる。答えが届くか、アクティブなまま少し経てば
        // (確認が出なかった・許可を変えずに閉じた)待つのをやめる。
        var activeTime: Duration = .zero
        while activeTime < Self.permissionDialogGrace, locationManager.authorizationStatus == before {
            do {
                try await Task.sleep(for: .milliseconds(100))
            } catch {
                return
            }
            activeTime = UIApplication.shared.applicationState == .active ? activeTime + .milliseconds(100) : .zero
        }
        locationAuthorization = locationManager.authorizationStatus
    }

    /// 位置情報の確認が出るまでの間(アクティブなまま待つ時間)。これより遅れて出ることはまず無い。
    private static let permissionDialogGrace: Duration = .milliseconds(1200)

    /// 保存されたモードを読む。市区町村のオン/オフしか無かった版でオンにしていた場合は、市区町村モードとして引き継ぐ。
    static func loadMode(from userDefaults: UserDefaults) -> NewMunicipalityAlertMode {
        if let rawValue = userDefaults.string(forKey: modeKey) {
            return NewMunicipalityAlertMode(rawValue: rawValue) ?? .off
        }
        let mode: NewMunicipalityAlertMode = userDefaults.bool(forKey: legacyIsEnabledKey) ? .municipality : .off
        userDefaults.set(mode.rawValue, forKey: modeKey)
        userDefaults.removeObject(forKey: legacyIsEnabledKey)
        return mode
    }

    /// 設定アプリで許可を変えて戻ってきた場合に表示を合わせるため、前面に戻るたびに呼ぶ。
    func refreshNotificationAuthorization() async {
        notificationAuthorization = await UNUserNotificationCenter.current().notificationSettings().authorizationStatus
    }

    private func requestNotificationAuthorization() async {
        do {
            _ = try await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound])
        } catch {
            logger.error("通知の許可を求められませんでした: \(error.localizedDescription, privacy: .public)")
        }
        await refreshNotificationAuthorization()
    }

    private func check(_ location: CLLocation) async {
        let mode = mode
        let revision = modeRevision
        guard mode != .off, AlertLocationBuffer.isUsable(location, now: .now) else { return }
        let fullCheck = checks.begin(at: .now, tracking: isHighSpeedTracking)
        // 住所の確認(通信あり)より先に判定し、上空では何もしない。通知の履歴も進めないので、
        // 着陸後に出発前と違う区域にいれば、改めて初訪問として扱われる。
        let reading = FlightDetector.Reading(location)
        let flightState = loadFlightState()
        let flight = FlightDetector().evaluate(reading, state: flightState)
        if fullCheck || flight.isFlying { saveFlightState(flight.updatedState) }
        guard !flight.isFlying else {
            logger.notice("飛行機に乗っているとみなし、初訪問の判定をしませんでした")
            pendingRecord = nil
            // 機内でGPSを追い続けても判定しないので、電池を使わないよう止める。
            stopHighSpeedTracking()
            return
        }
        if fullCheck {
            updateHighSpeedTracking(
                speed: FlightDetector().movingSpeed(reading, previous: flightState.lastSample), at: location.timestamp
            )
        }

        do {
            let context = modelContainer.mainContext
            let result = await boundaries.lookup(location)
            guard revision == modeRevision, AlertLocationBuffer.isUsable(location, now: .now) else { return }
            let municipality: Municipality
            let address: String
            let history = loadHistory(for: mode)
            switch result {
            case .uncertain:
                if location.horizontalAccuracy > AutoRecordPolicy.maximumHorizontalAccuracy {
                    requestBetterLocation(location)
                } else if location.horizontalAccuracy > Self.borderRetryAccuracy {
                    // 境界の近くで判定を保留した。裏では次の「大幅な位置の変化」まで数分〜来ないこともあり、
                    // 境界近くの目的地に着いて止まると初訪問に気づけない。GPSで1回だけ測り直す(1分に1回まで)。
                    requestBetterLocation(location, accuracy: kCLLocationAccuracyNearestTenMeters)
                }
                return
            case .inside(let code):
                let areaCode = mode == .prefecture ? String(code.prefix(2)) : code
                if history.lastAreaCode == areaCode && pendingRecord == nil { return }
                var query = Municipality.summaryDescriptor()
                query.predicate = #Predicate { $0.code == code && !$0.isPrefecture }
                query.fetchLimit = 1
                guard let match = try context.fetch(query).first else { return }
                municipality = match
                address = match.prefectureName + match.municipalityName
            case .unavailable:
                guard fullCheck else { return }
                let addresses = try await AddressResolver().addresses(for: location)
                guard revision == modeRevision, AlertLocationBuffer.isUsable(location, now: .now) else { return }
                var query = Municipality.summaryDescriptor()
                query.predicate = #Predicate { !$0.isPrefecture }
                guard let match = MunicipalityMatcher().match(
                    japaneseAddress: addresses.japaneseAddressForMatching, municipalities: try context.fetch(query)
                ) else { return }
                municipality = match
                address = addresses.localizedAddress
            }

            wrist?.publish(code: municipality.code, at: location.timestamp)
            let area = try alertArea(for: municipality, mode: mode, context: context)
            let background = UIApplication.shared.applicationState != .active
            let decision = NewMunicipalityAlertPolicy().decide(
                areaCode: area.code, recordedCodes: area.recordedCodes, history: history,
                canPresentNotification: background, now: .now
            )
            let retry = pendingRecord?.accepts(code: municipality.code, timestamp: location.timestamp) == true
            if !retry || !area.recordedCodes.isEmpty || !background { pendingRecord = nil }
            let coarse = location.horizontalAccuracy > AutoRecordPolicy.maximumHorizontalAccuracy
            var recordedName: String?
            if !coarse && (decision.shouldNotify || pendingRecord != nil) {
                pendingRecord = nil
                recordedName = await autoRecordIfPossible(
                    municipality: municipality, localizedAddress: address, location: location,
                    context: context, revision: revision
                )
                guard revision == modeRevision, AlertLocationBuffer.isUsable(location, now: .now) else { return }
            }
            if decision.shouldNotify {
                guard UIApplication.shared.applicationState != .active else { return }
                let content = NewMunicipalityAlertMessage.content(
                    areaName: area.name,
                    triviaExcerpt: NewMunicipalityAlertMessage.triviaExcerpt(
                        famousThingsTrivia: municipality.famousThingsTrivia,
                        historyTrivia: municipality.historyTrivia,
                        // 都道府県には豆知識が無いため、いま居る市区町村のものを名前を添えて見せる。
                        placeName: mode == .prefecture ? municipality.municipalityName : nil
                    ),
                    recordedName: recordedName, awaitingPrecision: coarse && isAutoRecordEnabled
                )
                try await postNotification(identifier: area.notificationIdentifier, code: municipality.code, content: content)
                guard revision == modeRevision else { return }
                if coarse && isAutoRecordEnabled {
                    pendingRecord = AlertRecordRetry(code: municipality.code, timestamp: location.timestamp)
                    requestBetterLocation(location)
                }
            }
            // 登録に失敗した通知で再通知を抑止しない。前面の案内は従来どおり履歴を進める。
            if history != decision.updatedHistory { saveHistory(decision.updatedHistory, for: mode) }
        } catch {
            // 裏の処理なのでユーザーには見せない。次に位置が届いたときに判定し直す。
            logger.error("初めての区域の判定に失敗しました: \(error.localizedDescription, privacy: .public)")
        }
    }

    /// 「自動で記録」が使えるなら現在地の市区町村を記録する。
    /// - Returns: 記録した市区町村の、都道府県名から続けた名前。記録しなかった・できなかった場合はnil
    ///   (記録を誘う通知に戻す)。
    private func autoRecordIfPossible(
        municipality: Municipality,
        localizedAddress: String,
        location: CLLocation,
        context: ModelContext,
        revision: Int
    ) async -> String? {
        // 表示用のキャッシュではなく、端末内の購入記録で確かめ直す(期限切れ・返金を反映するため)。
        guard isAutoRecordEnabled else { return nil }
        let isUnlocked = await premiumStore.refreshEntitlements()
        guard revision == modeRevision, AlertLocationBuffer.isUsable(location, now: .now) else { return nil }
        guard AutoRecordPolicy().shouldRecord(
            isEnabled: isAutoRecordEnabled, isUnlocked: isUnlocked, horizontalAccuracy: location.horizontalAccuracy
        ) else { return nil }
        do {
            // 地図画面の記録ボタンと同じ手順で保存する(初訪問・再訪問の扱いや失敗時の巻き戻しを揃えるため)。
            guard UIApplication.shared.applicationState != .active,
                  try !Self.isRecorded(municipality, mode: mode, context: context) else { return nil }
            let prefecture = municipality.prefectureCode
            var query = Municipality.summaryDescriptor()
            query.predicate = #Predicate { $0.prefectureCode == prefecture && !$0.isPrefecture }
            let municipalities = try context.fetch(query)
            _ = try MapVisitRecorder().record(
                MunicipalityVisit(localizedAddress: localizedAddress, location: location, municipality: municipality),
                municipalities: municipalities,
                context: context
            )
            return municipality.prefectureName + municipality.municipalityName
        } catch {
            logger.error("自動記録に失敗しました: \(error.localizedDescription, privacy: .public)")
            return nil
        }
    }

    private struct AlertArea {
        let code: String
        let name: String
        let recordedCodes: Set<String>
        let notificationIdentifier: String
    }

    /// モードに合わせて、判定する区域と記録済みとみなす区域を決める。
    /// 都道府県は地図画面の「初めての都道府県」と同じく、県内の市区町村の記録か都道府県だけの記録があれば記録済みとする。
    private func alertArea(for municipality: Municipality, mode: NewMunicipalityAlertMode, context: ModelContext) throws -> AlertArea {
        let recorded = try Self.isRecorded(municipality, mode: mode, context: context)
        switch mode {
        case .prefecture:
            return AlertArea(
                code: municipality.prefectureCode,
                name: municipality.prefectureName,
                recordedCodes: recorded ? [municipality.prefectureCode] : [],
                notificationIdentifier: "newPrefecture.\(municipality.prefectureCode)"
            )
        case .municipality, .off:
            return AlertArea(
                code: municipality.code,
                name: municipality.prefectureName + municipality.municipalityName,
                recordedCodes: recorded ? [municipality.code] : [],
                notificationIdentifier: "newMunicipality.\(municipality.code)"
            )
        }
    }

    /// 判定で参照するのは今いる区域だけ。訪問履歴を全件読み込まない。
    static func isRecorded(_ municipality: Municipality, mode: NewMunicipalityAlertMode, context: ModelContext) throws -> Bool {
        let predicate: Predicate<SavedPlace>
        switch mode {
        case .prefecture:
            let code = municipality.prefectureCode
            var visits = FetchDescriptor<VisitedPrefecture>(predicate: #Predicate { $0.code == code })
            visits.fetchLimit = 1
            if try !context.fetch(visits).isEmpty { return true }
            predicate = #Predicate { $0.municipality?.prefectureCode == code }
        case .municipality:
            let code = municipality.code
            predicate = #Predicate { $0.municipality?.code == code }
        case .off:
            return false
        }
        var places = FetchDescriptor<SavedPlace>(predicate: predicate)
        places.fetchLimit = 1
        return try !context.fetch(places).isEmpty
    }

    private func postNotification(identifier: String, code: String, content message: NewMunicipalityAlertMessage.Content) async throws {
        let content = UNMutableNotificationContent()
        // アプリ名(よりみち)はOSが添えるため、タイトルには区域名を入れる。
        content.title = message.title
        content.subtitle = message.subtitle
        content.body = message.body
        // アプリを閉じている間も鳴らす通知音は、OSが鳴らすため`SoundController`の音量は効かない。
        content.sound = UNNotificationSound(named: UNNotificationSoundName("sfx_first_visit.wav"))
        content.threadIdentifier = "newMunicipality"
        content.userInfo = ["wristTown": code]
        // 同じ区域の通知が残っていれば置き換える。タップするとアプリが開き、地図画面が現在地を確認して誘いシートを出す。
        let request = UNNotificationRequest(identifier: identifier, content: content, trigger: nil)
        // 旅行モードの通知と重なったら、初訪問を優先して1件にまとめる。
        if let travelNotices {
            try await travelNotices.postFirstVisit(code: code, request: request)
        } else {
            try await UNUserNotificationCenter.current().add(request)
        }
    }

    private static func historyKey(for mode: NewMunicipalityAlertMode) -> String {
        mode == .prefecture ? prefectureHistoryKey : municipalityHistoryKey
    }

    private func loadHistory(for mode: NewMunicipalityAlertMode) -> NewMunicipalityAlertHistory {
        guard let data = userDefaults.data(forKey: Self.historyKey(for: mode)) else { return NewMunicipalityAlertHistory() }
        do {
            return try JSONDecoder().decode(NewMunicipalityAlertHistory.self, from: data)
        } catch {
            // 壊れていても失うのは再通知の抑止だけなので、空から始め直す。
            logger.error("通知の履歴を読めませんでした: \(error.localizedDescription, privacy: .public)")
            return NewMunicipalityAlertHistory()
        }
    }

    private func saveHistory(_ history: NewMunicipalityAlertHistory, for mode: NewMunicipalityAlertMode) {
        do {
            userDefaults.set(try JSONEncoder().encode(history), forKey: Self.historyKey(for: mode))
        } catch {
            logger.error("通知の履歴を保存できませんでした: \(error.localizedDescription, privacy: .public)")
        }
    }

    private func loadFlightState() -> FlightDetector.State {
        guard let data = userDefaults.data(forKey: Self.flightStateKey) else { return FlightDetector.State() }
        do {
            return try JSONDecoder().decode(FlightDetector.State.self, from: data)
        } catch {
            // 壊れていても失うのは直前の位置だけなので、空から始め直す。
            logger.error("飛行中の判定の履歴を読めませんでした: \(error.localizedDescription, privacy: .public)")
            return FlightDetector.State()
        }
    }

    private func saveFlightState(_ state: FlightDetector.State) {
        do {
            userDefaults.set(try JSONEncoder().encode(state), forKey: Self.flightStateKey)
        } catch {
            logger.error("飛行中の判定の履歴を保存できませんでした: \(error.localizedDescription, privacy: .public)")
        }
    }

    private func updateHighSpeedTracking(speed: CLLocationSpeed?, at timestamp: Date) {
        let decision = HighSpeedTrackingPolicy().decide(
            isTracking: isHighSpeedTracking, speed: speed, at: timestamp, lastFastAt: lastFastAt,
            isLowPowerMode: ProcessInfo.processInfo.isLowPowerModeEnabled
        )
        lastFastAt = decision.lastFastAt
        if decision.shouldTrack {
            startHighSpeedTracking()
        } else {
            stopHighSpeedTracking()
        }
    }

    private func startHighSpeedTracking() {
        // 裏で位置を追い続けられるのは「常に」許可のときだけ。
        guard !isHighSpeedTracking, locationManager.authorizationStatus == .authorizedAlways else { return }
        isHighSpeedTracking = true
        logger.notice("速く移動しているため、位置を追い続けます")
        locationManager.allowsBackgroundLocationUpdates = true
        locationManager.activityType = .otherNavigation
        locationManager.desiredAccuracy = kCLLocationAccuracyHundredMeters
        // 端末内照合でも測位の距離条件は従来と同じ。
        locationManager.distanceFilter = 500
        // 長く止まっているとiOSが更新を止める(`locationManagerDidPauseLocationUpdates`で追うのをやめる)。
        locationManager.pausesLocationUpdatesAutomatically = true
        locationManager.startUpdatingLocation()
    }

    private func stopHighSpeedTracking() {
        lastFastAt = nil
        guard isHighSpeedTracking else { return }
        isHighSpeedTracking = false
        logger.notice("位置を追い続けるのをやめます")
        locationManager.stopUpdatingLocation()
        locationManager.allowsBackgroundLocationUpdates = false
    }

    private func beginBackgroundTime() {
        backgroundTaskID = UIApplication.shared.beginBackgroundTask(withName: "NewMunicipalityAlert") { [weak self] in
            // 時間切れ。判定の途中でも終えないとアプリが強制終了される。
            self?.endBackgroundTime()
        }
    }

    private func endBackgroundTime() {
        guard backgroundTaskID != .invalid else { return }
        UIApplication.shared.endBackgroundTask(backgroundTaskID)
        backgroundTaskID = .invalid
    }
}

// delegateはメインスレッドで生成したCLLocationManagerから、メインスレッドで呼ばれる。
extension NewMunicipalityAlertMonitor: CLLocationManagerDelegate {
    func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        if manager.authorizationStatus != .authorizedAlways {
            stopHighSpeedTracking()
            if manager.authorizationStatus != .authorizedWhenInUse {
                modeRevision += 1
                pendingRecord = nil
                pendingLocation = AlertLocationBuffer()
                finishPreciseLocationRequest()
                clearBoundaries()
            }
        }
        locationAuthorization = manager.authorizationStatus
        startIfEnabled()
    }

    func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        if let latest = locations.last { travelObserver?.observe(latest) }
        guard isEnabled, let latest = locations.last else { return }
        let now = Date.now
        let location = locations.last(where: { AlertLocationBuffer.isUsable($0, now: now) }) ?? latest
        if !AlertLocationBuffer.isUsable(location, now: now), coarseLocationAwaitingPrecision == nil {
            requestBetterLocation(location)
            return
        }
        checkAfterPreciseLocationRequest(location)
    }

    private func requestBetterLocation(_ location: CLLocation, accuracy: CLLocationAccuracy = kCLLocationAccuracyHundredMeters) {
        guard coarseLocationAwaitingPrecision == nil,
              checks.allowPrecision(at: .now, tracking: isHighSpeedTracking) else { return }
        coarseLocationAwaitingPrecision = location
        precisionBackgroundTaskID = UIApplication.shared.beginBackgroundTask(withName: "NewMunicipalityAlert.precise") { [weak self] in
            self?.finishPreciseLocationRequest()
        }
        locationManager.desiredAccuracy = accuracy
        locationManager.requestLocation()
    }

    func locationManagerDidPauseLocationUpdates(_ manager: CLLocationManager) {
        // 止まっている(駅で長く停車した・降りた)。次に動けば「大幅な位置の変化」でまた起こされる。
        stopHighSpeedTracking()
    }

    func locationManager(_ manager: CLLocationManager, didFailWithError error: any Error) {
        logger.error("大幅な位置の変化を受け取れませんでした: \(error.localizedDescription, privacy: .public)")
        // 求め直しに失敗したら、元の粗い位置で判定する(通知だけは出せる)。
        if let coarseLocation = coarseLocationAwaitingPrecision {
            checkAfterPreciseLocationRequest(coarseLocation)
        }
    }

    private func checkAfterPreciseLocationRequest(_ location: CLLocation) {
        let now = Date.now
        if let fallback = coarseLocationAwaitingPrecision {
            pendingLocation.offer(fallback, now: now)
        }
        pendingLocation.offer(location, now: now)
        // 住所照合の通信は直列化し、待機中に複数届いても新しい1点だけを追加で調べる。
        // 再測位の実行時間を返す前に、判定用の実行時間を確保する。
        defer { finishPreciseLocationRequest() }
        guard !isChecking, pendingLocation.hasPendingLocation else { return }
        isChecking = true
        beginBackgroundTime()
        Task {
            defer {
                isChecking = false
                endBackgroundTime()
            }
            while let next = pendingLocation.take(now: .now) {
                await check(next)
            }
        }
    }

    private func finishPreciseLocationRequest() {
        coarseLocationAwaitingPrecision = nil
        guard precisionBackgroundTaskID != .invalid else { return }
        UIApplication.shared.endBackgroundTask(precisionBackgroundTaskID)
        precisionBackgroundTaskID = .invalid
    }
}

/// バックグラウンド判定の待機枠。再測位失敗時の元の位置にも、取り出し時に同じ鮮度条件を適用する。
struct AlertLocationBuffer {
    private var pending: CLLocation?
    private var lastStartedAt: Date?

    var hasPendingLocation: Bool { pending != nil }

    static func isUsable(_ location: CLLocation, now: Date) -> Bool {
        // 通知は最大1kmまで許容する。保存にはさらに AutoRecordPolicy の精度条件を使う。
        (0...30).contains(now.timeIntervalSince(location.timestamp))
            && (0...1_000).contains(location.horizontalAccuracy)
    }

    mutating func offer(_ location: CLLocation, now: Date) {
        guard Self.isUsable(location, now: now) else { return }
        if let lastStartedAt, location.timestamp <= lastStartedAt { return }
        if let pending {
            if location.timestamp < pending.timestamp { return }
            if location.timestamp == pending.timestamp,
               location.horizontalAccuracy >= pending.horizontalAccuracy { return }
        }
        pending = location
    }

    mutating func take(now: Date) -> CLLocation? {
        defer { pending = nil }
        guard let pending, Self.isUsable(pending, now: now) else { return nil }
        lastStartedAt = pending.timestamp
        return pending
    }
}
