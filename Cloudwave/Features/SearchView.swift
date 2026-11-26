import SwiftUI

struct SearchView: View {
    @EnvironmentObject private var api: SoundCloudAPI
    @EnvironmentObject private var auth: AuthManager
    @EnvironmentObject private var player: AudioPlayer

    @State private var query = ""
    @State private var results: [SCTrack] = []
    @State private var isLoading = false
    @State private var errorText: String?
    @State private var searchTask: Task<Void, Never>?

    var body: some View {
        NavigationStack {
            Group {
                if !auth.isSignedIn {
                    MessageView(
                        title: "Nicht angemeldet",
                        message: "Die Suche nutzt die SoundCloud-API und benötigt eine Anmeldung.",
                        systemImage: "magnifyingglass"
                    )
                } else if results.isEmpty && !isLoading {
                    MessageView(
                        title: "Suchen",
                        message: "Finde Titel auf SoundCloud. Tippe auf einen Treffer, um ihn abzuspielen.",
                        systemImage: "music.note"
                    )
                } else {
                    list
                }
            }
            .navigationTitle("Suche")
            .searchable(text: $query, prompt: "Titel, Künstler …")
            .onChange(of: query) { _, newValue in
                scheduleSearch(for: newValue)
            }
            .onSubmit(of: .search) {
                scheduleSearch(for: query, immediate: true)
            }
        }
    }

    private var list: some View {
        List {
            if let errorText {
                Text(errorText)
                    .font(.footnote)
                    .foregroundStyle(.red)
            }

            ForEach(Array(results.enumerated()), id: \.element.id) { offset, track in
                TrackRow(track: track, isCurrent: player.currentTrack?.id == track.id)
                    .onTapGesture {
                        player.play(results, startingAt: offset)
                    }
            }

            if isLoading {
                HStack {
                    Spacer()
                    ProgressView()
                    Spacer()
                }
            }
        }
        .listStyle(.plain)
    }

    private func scheduleSearch(for text: String, immediate: Bool = false) {
        searchTask?.cancel()

        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.count >= 2 else {
            results = []
            isLoading = false
            errorText = nil
            return
        }

        searchTask = Task { [trimmed] in
            if !immediate {
                try? await Task.sleep(nanoseconds: 350_000_000)
            }
            guard !Task.isCancelled else { return }
            await performSearch(trimmed)
        }
    }

    private func performSearch(_ text: String) async {
        isLoading = true
        errorText = nil
        do {
            let page = try await api.searchTracks(text)
            guard !Task.isCancelled else { return }
            results = page.collection
        } catch {
            guard !Task.isCancelled else { return }
            errorText = error.localizedDescription
            results = []
        }
        isLoading = false
    }
}
