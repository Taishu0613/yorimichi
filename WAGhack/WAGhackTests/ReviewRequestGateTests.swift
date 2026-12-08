import Foundation
import Testing
@testable import WAGhack

/// アプリ内の星評価のお願い。記録した市区町村が5つ以上になった後のお祝いの後に、1回だけ出す。
@MainActor
struct ReviewRequestGateTests {
    private func makeUserDefaults() throws -> UserDefaults {
        let name = "ReviewRequestGateTests-\(UUID().uuidString)"
        let userDefaults = try #require(UserDefaults(suiteName: name))
        userDefaults.removePersistentDomain(forName: name)
        return userDefaults
    }

    @Test func 記録が4つまでならお願いしない() throws {
        let gate = ReviewRequestGate(userDefaults: try makeUserDefaults())
        for count in 1...4 {
            gate.firstVisitCelebrationDidFinish(visitedMunicipalityCount: count)
        }
        #expect(!gate.isPresented)
    }

    @Test func 記録が5つになったらお願いし_二度と出さない() throws {
        let userDefaults = try makeUserDefaults()
        let gate = ReviewRequestGate(userDefaults: userDefaults)
        gate.firstVisitCelebrationDidFinish(visitedMunicipalityCount: 5)
        #expect(gate.isPresented)

        gate.dismiss()
        gate.firstVisitCelebrationDidFinish(visitedMunicipalityCount: 6)
        #expect(!gate.isPresented)

        // アプリを起動し直しても出さない。
        let relaunched = ReviewRequestGate(userDefaults: userDefaults)
        relaunched.firstVisitCelebrationDidFinish(visitedMunicipalityCount: 30)
        #expect(!relaunched.isPresented)
    }
}
