import Foundation
import Testing
@testable import WAGhack

@MainActor
struct AppUpdateTests {
    @Test func 初回と以前の版だけ新着を表示する() throws {
        let previous = try #require(AppUpdate.previous.first)
        #expect(AppUpdate.hasUnread(lastReadVersion: ""))
        #expect(AppUpdate.hasUnread(lastReadVersion: previous.version))
        #expect(!AppUpdate.hasUnread(lastReadVersion: AppUpdate.latest.version))
        #expect(!AppUpdate.hasUnread(lastReadVersion: "99.0.0"))
    }

    @Test func バージョンは重複せず新しい順で本文がある() {
        let updates = [AppUpdate.latest] + AppUpdate.previous
        for (newer, older) in zip(updates, updates.dropFirst()) {
            #expect(newer.version.compare(older.version, options: .numeric) == .orderedDescending)
        }
        for update in updates {
            #expect(!update.title.isEmpty)
            #expect(!update.changes.isEmpty)
            #expect(Set(update.changes).count == update.changes.count)
        }
    }
}
