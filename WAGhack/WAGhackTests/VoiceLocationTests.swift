import CoreLocation
import Foundation
import Testing
@testable import WAGhack

@MainActor
struct VoiceLocationTests {
    private let now = Date(timeIntervalSince1970: 1000)

    private func usable(age: TimeInterval, accuracy: Double = 5, speed: Double = -1) -> Bool {
        let fix = CLLocation(coordinate: .init(latitude: 35.68, longitude: 139.76),
                             altitude: 0, horizontalAccuracy: accuracy, verticalAccuracy: 5, course: 0, speed: speed,
                             timestamp: now.addingTimeInterval(-age))
        return VoiceLocation.usable(fix, now: now)
    }

    @Test func 高速移動時は五十メートルを越えた古い測位を再利用しない() {
        #expect(usable(age: 2, speed: 25))
        #expect(!usable(age: 2.1, speed: 25))
        #expect(!usable(age: 1, speed: 75))
    }

    @Test func 現在地は直近十秒だけ再利用できる() {
        #expect(usable(age: 0))
        #expect(usable(age: 10))
        #expect(!usable(age: 10.1))
        #expect(!usable(age: -1))
    }

    @Test func 新しくても無効な精度や百メートル超の位置は読まない() {
        #expect(usable(age: 2, accuracy: 100))
        #expect(!usable(age: 2, accuracy: 101))
        #expect(!usable(age: 2, accuracy: -1))
    }
}
