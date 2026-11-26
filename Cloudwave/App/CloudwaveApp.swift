import SwiftUI

@main
struct CloudwaveApp: App {
    @StateObject private var auth: AuthManager
    @StateObject private var api: SoundCloudAPI
    @StateObject private var player: AudioPlayer

    init() {
        let authManager = AuthManager()
        let apiClient = SoundCloudAPI(auth: authManager)
        _auth = StateObject(wrappedValue: authManager)
        _api = StateObject(wrappedValue: apiClient)
        _player = StateObject(wrappedValue: AudioPlayer(api: apiClient))
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(auth)
                .environmentObject(api)
                .environmentObject(player)
                .tint(.accentColor)
        }
    }
}
