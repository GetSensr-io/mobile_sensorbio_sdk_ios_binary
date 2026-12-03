import Foundation
import Observation
import SensorBioSDK

@Observable
final class DashboardState {
    var data: SB_DashboardData? = nil
    var isLoading: Bool = false
    var errorMessage: String? = nil

    @MainActor
    func load(date: Date) async {
        isLoading = true
        errorMessage = nil
        defer { isLoading = false }

        let tzOffset = Int32(TimeZone.current.secondsFromGMT(for: date))
        do {
            data = try await sensorBio.fetchDashboardData(date: date, tzOffset: tzOffset)
        } catch SB_AuthError.refreshTokenExpired {
            // The server rejected the session and a refresh could not renew it.
            // Nothing to do here (SB-2974): the SDK has already dropped the
            // credential, cleared `session` — which sends ContentView back to
            // Register — and fired `reauthenticationRequired`. No `signOut()`:
            // that would unpair the band, and the same user registering straight
            // back in should keep it.
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}
