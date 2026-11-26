import SwiftUI

struct PlayerView: View {
    @EnvironmentObject private var player: AudioPlayer
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(spacing: 0) {
            header

            Spacer(minLength: 12)

            ArtworkView(url: player.currentTrack?.artworkURL(size: 500), cornerRadius: 18)
                .aspectRatio(1, contentMode: .fit)
                .frame(maxWidth: 340)
                .shadow(color: .black.opacity(0.25), radius: 18, y: 10)
                .padding(.horizontal, 24)

            Spacer(minLength: 16)

            VStack(spacing: 6) {
                Text(player.currentTrack?.title ?? "Keine Wiedergabe")
                    .font(.title3.weight(.semibold))
                    .lineLimit(2)
                    .multilineTextAlignment(.center)
                Text(player.currentTrack?.user?.username ?? "")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            .padding(.horizontal, 24)

            scrubber
                .padding(.horizontal, 24)
                .padding(.top, 18)

            transport
                .padding(.top, 12)

            if let error = player.errorMessage {
                Text(error)
                    .font(.footnote)
                    .foregroundStyle(.red)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 24)
                    .padding(.top, 10)
            }

            Spacer(minLength: 12)
        }
        .padding(.bottom, 12)
    }

    private var header: some View {
        HStack {
            Button {
                dismiss()
            } label: {
                Image(systemName: "chevron.down")
                    .font(.headline)
                    .frame(width: 44, height: 44)
            }
            .buttonStyle(.plain)

            Spacer()

            Text("Wiedergabe")
                .font(.footnote.weight(.medium))
                .foregroundStyle(.secondary)

            Spacer()

            Menu {
                Button(role: .destructive) {
                    // Handled by the settings screen; queue reset is enough here.
                    player.pause()
                } label: {
                    Label("Wiedergabe stoppen", systemImage: "stop.fill")
                }
            } label: {
                Image(systemName: "ellipsis")
                    .font(.headline)
                    .frame(width: 44, height: 44)
            }
        }
        .padding(.horizontal, 8)
        .padding(.top, 4)
    }

    private var scrubber: some View {
        VStack(spacing: 2) {
            Slider(
                value: Binding(
                    get: { min(player.currentTime, max(player.duration, 0.1)) },
                    set: { player.seek(to: $0) }
                ),
                in: 0...max(player.duration, 0.1),
                onEditingChanged: { editing in
                    if editing {
                        player.beginScrubbing()
                    } else {
                        player.endScrubbing(at: player.currentTime)
                    }
                }
            )

            HStack {
                Text(Formatting.duration(player.currentTime))
                Spacer()
                Text("-" + Formatting.duration(max(player.duration - player.currentTime, 0)))
            }
            .font(.caption2)
            .monospacedDigit()
            .foregroundStyle(.secondary)
        }
    }

    private var transport: some View {
        HStack(spacing: 28) {
            Button {
                player.previous()
            } label: {
                Image(systemName: "backward.fill")
                    .font(.title2)
            }
            .buttonStyle(.plain)

            Button {
                player.togglePlayPause()
            } label: {
                ZStack {
                    Circle()
                        .fill(Color.accentColor)
                        .frame(width: 68, height: 68)
                    if player.isBuffering {
                        ProgressView()
                            .tint(.white)
                    } else {
                        Image(systemName: player.isPlaying ? "pause.fill" : "play.fill")
                            .font(.title)
                            .foregroundStyle(.white)
                    }
                }
            }
            .buttonStyle(.plain)

            Button {
                player.next()
            } label: {
                Image(systemName: "forward.fill")
                    .font(.title2)
            }
            .buttonStyle(.plain)
        }
    }
}
