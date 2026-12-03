import SwiftUI
import Combine
import SensorBioSDK

struct ContentView: View {
    @State private var session: SB_Session? = sensorBio.session
    @State private var authFlow = AuthFlow.shared
    @AppStorage("envIsDev") private var envIsDev: Bool = true
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        Group {
            // While a register attempt is resolving, stay on the signed-out
            // screen even if the SDK has transiently published a session — a
            // failed register creates the account and publishes a session
            // before we roll it back.
            if let session, !authFlow.isRegistering {
                MainTabView(session: session)
            } else {
                signedOut
            }
        }
        .onReceive(sensorBio.$session) { session = $0 }
        // Launch and every foreground: the one session call a host makes
        // (SB-2974). It checks the stored session with the server and loads the
        // organization's settings. `.needsRegistration` means the SDK has
        // already cleared `session`, which the `onReceive` above turns into the
        // register screen — a real app would mint a token from its backend and
        // call `registerUser` here instead of asking the user.
        .onChange(of: scenePhase, initial: true) { _, phase in
            guard phase == .active else { return }
            Task {
                let result = await sensorBio.hydrateSession()
                print("hydrateSession → \(result == .needsRegistration ? "needsRegistration" : "signedIn")")
            }
        }
        // A session the server rejects mid-use arrives here, once. The SDK has
        // already cleared `session`, so routing is handled; this is where a
        // real app would re-register, exactly as for `.needsRegistration`.
        .onReceive(sensorBio.reauthenticationRequired.receive(on: DispatchQueue.main)) {
            print("reauthenticationRequired → back to Register")
        }
        .onChange(of: envIsDev) { _, newValue in
            SB_SDK.environment = newValue ? .staging : .production
        }
    }

    // Signed out, the register screen IS the app: a customer integration has
    // exactly one way in — `registerUser(userId:sdkToken:)` with a single-use
    // SDK token — so there is nothing to choose between and no menu to show.
    private var signedOut: some View {
        NavigationStack {
            RegisterView()
        }
    }
}

#Preview {
    ContentView()
}
