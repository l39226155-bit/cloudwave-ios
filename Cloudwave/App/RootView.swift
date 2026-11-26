import SwiftUI

struct RootView: View {
    @EnvironmentObject private var player: AudioPlayer
    @State private var showsPlayer = false

    var body: some View {
        TabView {
            LibraryView()
                .tabItem { Label("Bibliothek", systemImage: "square.stack") }

            SearchView()
                .tabItem { Label("Suche", systemImage: "magnifyingglass") }

            SettingsView()
                .tabItem { Label("Einstellungen", systemImage: "gearshape") }
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if player.currentTrack != nil {
                MiniPlayer { showsPlayer = true }
            }
        }
        .sheet(isPresented: $showsPlayer) {
            PlayerView()
                .presentationDragIndicator(.visible)
        }
    }
}
