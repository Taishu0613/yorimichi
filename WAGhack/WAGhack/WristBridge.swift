import CoreLocation
import SwiftData
import WatchConnectivity

/// Watchが開いているときの単発照会と、iPhoneで既に確定した街の差分同期。
/// 座標は境界照合の間だけ使い、記録・通知履歴を作らない。
@MainActor
final class WristBridge: NSObject, WCSessionDelegate {
    private let premium: PremiumStore
    private let container: ModelContainer
    private let boundaries = AlertBoundaryLookup()
    private var latest: (code: String, date: Date)?
    private var revision = 0
    private var tripID: String?

    func setTrip(_ id: String?) {
        guard id != tripID else { return }
        tripID = id
        refreshAccess()
    }
    private var saves: Task<Void, Never>?

    init(premium: PremiumStore, container: ModelContainer) {
        self.premium = premium
        self.container = container
        super.init()
        guard WCSession.isSupported() else { return }
        WCSession.default.delegate = self
        WCSession.default.activate()
        let stream = NotificationCenter.default.notifications(named: ModelContext.didSave)
        saves = Task { [weak self] in
            for await _ in stream.map({ _ in true }) {
                guard let self else { return }
                guard let latest = self.latest, Date.now.timeIntervalSince(latest.date) < 300 else { continue }
                self.publish(code: latest.code, at: latest.date, force: true)
            }
        }
    }

    private var connected: Bool {
        WCSession.isSupported() && WCSession.default.activationState == .activated &&
            WCSession.default.isPaired && WCSession.default.isWatchAppInstalled
    }

    func refreshAccess() {
        guard connected else { return }
        if let latest, Date.now.timeIntervalSince(latest.date) < 300 {
            publish(code: latest.code, at: latest.date, force: true)
        } else {
            publish(code: nil, at: .now, force: true)
        }
    }

    func publish(code: String?, at date: Date, force: Bool = false) {
        guard connected else { return }
        if let code {
            if let latest {
                guard date >= latest.date else { return }
                if !force && code == latest.code && date.timeIntervalSince(latest.date) < 120 { return }
            }
            latest = (code, date)
        }
        revision += 1
        let generation = revision
        Task {
            let unlocked = await premium.refreshEntitlements()
            guard generation == revision, connected else { return }
            let reply: WristReply = unlocked ? (code.map { detail($0, at: date) } ?? .ready) : .locked
            guard let data = try? JSONEncoder().encode(WristSnapshot(sent: .now, reply: reply)) else { return }
            // 画面が開いている間は終了や記録をすぐ伝え、背景では最新の1件だけを渡す。
            if WCSession.default.isReachable {
                WCSession.default.sendMessageData(data, replyHandler: nil, errorHandler: nil)
            }
            do { try WCSession.default.updateApplicationContext(["wrist": data]) }
            catch { latest = nil }
        }
    }

    private func detail(_ code: String, at date: Date, historical: Bool = false) -> WristReply {
        guard WristTown.valid(code) else { return .unknown }
        let context = ModelContext(container)
        var query = FetchDescriptor<Municipality>(predicate: #Predicate { $0.code == code && !$0.isPrefecture })
        query.fetchLimit = 1
        guard let town = try? context.fetch(query).first else { return .unknown }
        let prefecture = town.prefectureCode
        var members = Municipality.summaryDescriptor()
        members.predicate = #Predicate { $0.prefectureCode == prefecture }
        let visits = FetchDescriptor<SavedPlace>(predicate: #Predicate { $0.municipality?.prefectureCode == prefecture })
        guard let records = try? context.fetch(visits), let areas = try? context.fetch(members) else { return .unknown }
        let progress = ExplorationProgressCalculator().summarize(models: areas, savedPlaces: records).progress
        let record = records.first { $0.municipality?.code == code }
        let spots = YorimichiSpot.spots(fromJSON: town.spotsJSON).map {
            WristFacts.Spot(name: $0.name, action: $0.displayAction)
        }
        let facts = WristFacts(visited: progress.visited, total: progress.total,
                               firstVisit: record?.firstVisitedAt, visits: record.map { $0.visitCount ?? 1 },
                               spots: spots, trip: historical ? nil : tripID, generated: .now)
        let legend = town.historyTrivia
        return .town(WristTown(code: code, prefecture: town.prefectureName, municipality: town.municipalityName,
                               isRecorded: record != nil, highlight: town.famousThingsTrivia,
                               legend: TriviaShareCardContent.isShareableLegend(legend) ? legend : nil,
                               updatedAt: date, facts: facts))
    }

    private func answer(_ data: Data) async -> WristReply {
        guard let query = try? JSONDecoder().decode(WristQuery.self, from: data) else { return .unknown }
        guard await premium.refreshEntitlements() else { return .locked }
        switch query {
        case .access: return .ready
        case .notification(let code, let date): return detail(code, at: date, historical: true)
        case let .position(latitude, longitude, accuracy, date):
            let coordinate = CLLocationCoordinate2D(latitude: latitude, longitude: longitude)
            let location = CLLocation(coordinate: coordinate, altitude: 0, horizontalAccuracy: accuracy,
                                      verticalAccuracy: -1, timestamp: date)
            guard CLLocationCoordinate2DIsValid(coordinate), AlertLocationBuffer.isUsable(location, now: .now),
                  case let .inside(code) = await boundaries.lookup(location) else { return .unknown }
            if date >= (latest?.date ?? .distantPast) { latest = (code, date) }
            return detail(code, at: date)
        }
    }

    // WCSessionの応答は任意のキューで呼べる。受信ごとに1個だけ生成し、メイン側で一度返す。
    private nonisolated struct Response: @unchecked Sendable {
        let send: (Data) -> Void
    }

    nonisolated func session(_ session: WCSession, didReceiveMessageData messageData: Data,
                             replyHandler: @escaping (Data) -> Void) {
        let response = Response(send: replyHandler)
        Task { @MainActor in response.send(await self.answer(messageData).encoded) }
    }

    nonisolated func session(_ session: WCSession, activationDidCompleteWith activationState: WCSessionActivationState,
                             error: Error?) {
        Task { @MainActor in self.refreshAccess() }
    }

    nonisolated func sessionWatchStateDidChange(_ session: WCSession) {
        Task { @MainActor in self.refreshAccess() }
    }

    nonisolated func sessionDidBecomeInactive(_ session: WCSession) {}
    nonisolated func sessionDidDeactivate(_ session: WCSession) {
        Task { @MainActor in
            self.revision += 1
            self.latest = nil
            WCSession.default.activate()
        }
    }
}
