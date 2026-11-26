import SwiftUI

struct LibraryView: View {
    @EnvironmentObject private var api: SoundCloudAPI
    @EnvironmentObject private var auth: AuthManager
    @EnvironmentObject private var player: AudioPlayer

    enum Section: String, CaseIterable, Identifiable {
        case likes = "Likes"
        case uploads = "Uploads"
        case playlists = "Playlists"

        var id: String { rawValue }
    }

    @State private var section: Section = .likes
    @State private var tracks: [SCTrack] = []
    @State private var playlists: [SCPlaylist] = []
    @State private var nextCursor: String?
    @State private var isLoading = false
    @State private var errorText: String?

    var body: some View {
        NavigationStack {
            Group {
                if !auth.isSignedIn {
                    signedOutState
                } else if isLoading && tracks.isEmpty && playlists.isEmpty {
                    ProgressView("Lade Bibliothek …")
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else if let errorText, tracks.isEmpty && playlists.isEmpty {
                    MessageView(
                        title: "Bibliothek nicht verfügbar",
                        message: errorText,
                        systemImage: "exclamationmark.triangle",
                        actionTitle: "Erneut versuchen",
                        action: { Task { await reload() } }
                    )
                } else {
                    list
                }
            }
            .navigationTitle("Bibliothek")
            .safeAreaInset(edge: .top, spacing: 0) {
                if auth.isSignedIn {
                    Picker("Ansicht", selection: $section) {
                        ForEach(Section.allCases) { item in
                            Text(item.rawValue).tag(item)
                        }
                    }
                    .pickerStyle(.segmented)
                    .padding(.horizontal)
                    .padding(.bottom, 8)
                    .background(.bar)
                }
            }
            .task(id: "\(auth.isSignedIn)-\(section.rawValue)") {
                await reload()
            }
        }
    }

    private var signedOutState: some View {
        MessageView(
            title: "Nicht angemeldet",
            message: "Cloudwave spielt deine SoundCloud-Bibliothek ohne Werbung ab. Melde dich an, um Likes, Uploads und Playlists zu sehen.",
            systemImage: "person.crop.circle.badge.questionmark"
        )
    }

    private var list: some View {
        List {
            if section == .playlists {
                ForEach(playlists) { playlist in
                    NavigationLink {
                        PlaylistDetailView(playlist: playlist)
                    } label: {
                        PlaylistRow(playlist: playlist)
                    }
                    .onAppear {
                        if playlist.id == playlists.last?.id {
                            Task { await loadMorePlaylists() }
                        }
                    }
                }
            } else {
                ForEach(Array(tracks.enumerated()), id: \.element.id) { offset, track in
                    TrackRow(track: track, isCurrent: player.currentTrack?.id == track.id)
                        .onTapGesture {
                            player.play(tracks, startingAt: offset)
                        }
                        .onAppear {
                            if offset == tracks.count - 1 {
                                Task { await loadMoreTracks() }
                            }
                        }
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
        .refreshable { await reload() }
        .overlay {
            if !isLoading, tracks.isEmpty, playlists.isEmpty {
                MessageView(
                    title: "Nichts gefunden",
                    message: section == .playlists
                        ? "In dieser Ansicht gibt es noch keine Playlists."
                        : "In dieser Ansicht gibt es noch keine Titel.",
                    systemImage: "music.note.list"
                )
            }
        }
    }

    // MARK: - Loading

    private func reload() async {
        guard auth.isSignedIn else {
            tracks = []
            playlists = []
            return
        }
        isLoading = true
        errorText = nil
        nextCursor = nil
        do {
            switch section {
            case .likes:
                let page = try await api.likedTracks()
                tracks = page.collection
                nextCursor = page.nextHref
            case .uploads:
                let page = try await api.uploadedTracks()
                tracks = page.collection
                nextCursor = page.nextHref
            case .playlists:
                let page = try await api.playlists()
                playlists = page.collection
                nextCursor = page.nextHref
            }
        } catch {
            errorText = error.localizedDescription
        }
        isLoading = false
    }

    private func loadMoreTracks() async {
        guard let nextCursor, !isLoading else { return }
        isLoading = true
        do {
            let page: Page<SCTrack>
            if section == .likes {
                page = try await api.likedTracks(next: nextCursor)
            } else {
                page = try await api.uploadedTracks(next: nextCursor)
            }
            tracks.append(contentsOf: page.collection)
            self.nextCursor = page.nextHref
        } catch {
            errorText = error.localizedDescription
        }
        isLoading = false
    }

    private func loadMorePlaylists() async {
        guard let nextCursor, !isLoading else { return }
        isLoading = true
        do {
            let page = try await api.playlists(next: nextCursor)
            playlists.append(contentsOf: page.collection)
            self.nextCursor = page.nextHref
        } catch {
            errorText = error.localizedDescription
        }
        isLoading = false
    }
}

struct PlaylistDetailView: View {
    @EnvironmentObject private var api: SoundCloudAPI
    @EnvironmentObject private var player: AudioPlayer

    let playlist: SCPlaylist

    init(playlist: SCPlaylist) {
        self.playlist = playlist
    }

    @State private var tracks: [SCTrack] = []
    @State private var isLoading = true
    @State private var errorText: String?

    var body: some View {
        List {
            Section {
                ForEach(Array(tracks.enumerated()), id: \.element.id) { offset, track in
                    TrackRow(track: track, isCurrent: player.currentTrack?.id == track.id)
                        .onTapGesture {
                            player.play(tracks, startingAt: offset)
                        }
                }
            } header: {
                if !tracks.isEmpty {
                    Button {
                        player.play(tracks, startingAt: 0)
                    } label: {
                        Label("Alle abspielen", systemImage: "play.fill")
                    }
                }
            }
        }
        .listStyle(.plain)
        .navigationTitle(playlist.title)
        .navigationBarTitleDisplayMode(.inline)
        .overlay {
            if isLoading {
                ProgressView()
            } else if let errorText {
                MessageView(
                    title: "Playlist nicht verfügbar",
                    message: errorText,
                    systemImage: "exclamationmark.triangle"
                )
            }
        }
        .task { await load() }
    }

    private func load() async {
        isLoading = true
        errorText = nil
        do {
            let detail = try await api.playlist(id: playlist.id)
            tracks = detail.playableTracks
        } catch {
            errorText = error.localizedDescription
        }
        isLoading = false
    }
}
