import CoreLocation
import Testing
@testable import WAGhack

@MainActor
struct LocationAccessIssueTests {
    @Test func 権限と端末設定と一時的な失敗を区別する() {
        #expect(LocationAccessIssue(LocationServiceError.authorizationDenied) == .denied)
        #expect(LocationAccessIssue(LocationServiceError.servicesDisabled) == .disabled)
        #expect(LocationAccessIssue(LocationServiceError.authorizationRestricted) == .restricted)
        #expect(LocationAccessIssue(LocationServiceError.locationUnavailable) == nil)
        #expect(LocationAccessIssue(MunicipalityVisitError.municipalityNotFound) == nil)
    }

    @Test func 設定から戻ったとき権限が回復すれば測位を再開する() {
        for issue in [LocationAccessIssue.denied, .disabled, .restricted] {
            #expect(LocationAccessIssue.needsRefresh(previous: issue, status: .authorizedWhenInUse))
            #expect(LocationAccessIssue.needsRefresh(previous: issue, status: .authorizedAlways))
            #expect(LocationAccessIssue.needsRefresh(previous: issue, status: .notDetermined))
        }
        #expect(!LocationAccessIssue.needsRefresh(previous: nil, status: .authorizedWhenInUse))
        #expect(!LocationAccessIssue.needsRefresh(previous: .restricted, status: .restricted))
        #expect(LocationAccessIssue.needsRefresh(previous: nil, status: .denied))
        let checkGlobalSetting = LocationAccessIssue.needsRefresh(previous: .disabled, status: .denied)
        #expect(checkGlobalSetting)
    }
}
