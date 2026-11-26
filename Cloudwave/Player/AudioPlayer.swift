import AVFoundation
import Combine
import MediaPlayer
import UIKit

/// Playback engine: queue management, stream resolution, background audio,
/// lock-screen metadata and remote commands.
@MainActor
final class AudioPlayer: ObservableObject {

    // MARK: - Published state

    @Published private(set) var queue: [SCTrack] = []
    @Published private(set) var index: Int = 0
    @Published private(set) var isPlaying = false
    @Published private(set) var isBuffering = false
    @Published private(set) var currentTime: TimeInterval = 0
    @Published private(set) var duration: TimeInterval = 0
    @Published private(set) var artwork: UIImage?
    @Published private(set) var errorMessage: String?

    var currentTrack: SCTrack? {
        queue.indices.contains(index) ? queue[index] : nil
    }

    var progress: Double {
        guard duration > 0 else { return 0 }
        return min(max(currentTime / duration, 0), 1)
    }

    // MARK: - Private state

    private let api: SoundCloudAPI
    private let player = AVPlayer()
    private var resourceLoader: StreamResourceLoader?
    private var timeObserver: Any?
    /// Long-lived subscriptions (player-level KVO). Must survive track changes.
    private var playerSubscriptions = Set<AnyCancellable>()
    /// Per-item subscriptions, torn down on every track change.
    private var itemSubscriptions = Set<AnyCancellable>()
    private var observers: [NSObjectProtocol] = []
    private var loadTask: Task<Void, Never>?
    private var artworkTask: Task<Void, Never>?
    private var isScrubbing = false

    // MARK: - Lifecycle

    init(api: SoundCloudAPI) {
        self.api = api
        configureAudioSession()
        observePlayer()
        observeRemoteCommands()
        observeSystemNotifications()
    }

    private func configureAudioSession() {
        let session = AVAudioSession.sharedInstance()
        do {
            try session.setCategory(.playback, mode: .default)
            try session.setActive(true)
        } catch {
            errorMessage = "Audioausgabe konnte nicht vorbereitet werden: \(error.localizedDescription)"
        }
    }

    // MARK: - Queue control

    /// Replaces the queue and starts playback at the given position.
    func play(_ tracks: [SCTrack], startingAt startIndex: Int) {
        let playable = tracks.filter { $0.isPlayable }
        guard !playable.isEmpty else {
            errorMessage = "In dieser Liste gibt es keine abspielbaren Titel."
            return
        }

        let requested = tracks.indices.contains(startIndex) ? tracks[startIndex] : playable[0]
        queue = playable
        let resolvedIndex = playable.firstIndex(where: { $0.id == requested.id }) ?? 0
        load(at: resolvedIndex)
    }

    func play(track: SCTrack, in context: [SCTrack]) {
        let playable = context.filter { $0.isPlayable }
        let start = playable.firstIndex(where: { $0.id == track.id }) ?? 0
        queue = playable.isEmpty ? [track] : playable
        load(at: start)
    }

    func togglePlayPause() {
        if isPlaying {
            pause()
        } else {
            resume()
        }
    }

    func resume() {
        guard currentTrack != nil else { return }
        activateSessionIfNeeded()
        if player.currentItem == nil {
            load(at: index)
        } else {
            player.play()
            NowPlaying.update(track: currentTrack, elapsed: currentTime, duration: duration, rate: 1)
        }
    }

    func pause() {
        player.pause()
        NowPlaying.update(track: currentTrack, elapsed: currentTime, duration: duration, rate: 0)
    }

    func next() {
        advance(by: 1)
    }

    func previous() {
        // Standard behaviour: restart the current track if it has been playing
        // for a while, otherwise jump to the previous one.
        if currentTime > 3 {
            seek(to: 0)
        } else {
            advance(by: -1)
        }
    }

    func seek(to time: TimeInterval) {
        let upperBound = duration > 0 ? duration : time
        let clamped = min(max(time, 0), upperBound)
        player.seek(
            to: CMTime(seconds: clamped, preferredTimescale: 600),
            toleranceBefore: .zero,
            toleranceAfter: .zero
        )
        currentTime = clamped
        NowPlaying.update(track: currentTrack, elapsed: clamped, duration: duration, rate: isPlaying ? 1 : 0)
    }

    func beginScrubbing() {
        isScrubbing = true
    }

    func endScrubbing(at time: TimeInterval) {
        isScrubbing = false
        seek(to: time)
    }

    private func advance(by delta: Int) {
        guard !queue.isEmpty else { return }
        let target = index + delta
        guard queue.indices.contains(target) else {
            // End of queue: stop and rewind.
            player.pause()
            isPlaying = false
            seek(to: 0)
            return
        }
        load(at: target)
    }

    // MARK: - Loading

    private func load(at newIndex: Int) {
        guard queue.indices.contains(newIndex) else { return }
        index = newIndex
        let track = queue[newIndex]

        loadTask?.cancel()
        artworkTask?.cancel()
        itemSubscriptions.removeAll()
        resourceLoader?.invalidate()
        resourceLoader = nil

        currentTime = 0
        duration = track.displayDuration
        artwork = nil
        isBuffering = true
        errorMessage = nil
        NowPlaying.update(track: track, elapsed: 0, duration: duration, rate: 0)

        loadArtwork(for: track)

        loadTask = Task { [weak self] in
            guard let self else { return }
            do {
                let authorization = try await self.api.streamAuthorization()
                let stream = try await self.api.streamURL(for: track)
                guard !Task.isCancelled else { return }

                let loader = StreamResourceLoader(upstream: stream.url, authorization: authorization)
                self.resourceLoader = loader

                var options: [String: Any] = [:]
                if let mimeType = stream.mimeType {
                    // Documented out-of-band type hint; without it AVPlayer
                    // guesses from the (custom-scheme) URL and may fail.
                    options["AVURLAssetOutOfBandMIMETypeKey"] = mimeType
                }

                let asset = AVURLAsset(url: loader.localURL, options: options)
                asset.resourceLoader.setDelegate(loader, queue: loader.queue)

                let item = AVPlayerItem(asset: asset)
                item.preferredForwardBufferDuration = 15
                self.player.replaceCurrentItem(with: item)
                self.observe(item: item)
                self.player.play()
                NowPlaying.update(track: track, elapsed: 0, duration: self.duration, rate: 1)
            } catch {
                guard !Task.isCancelled else { return }
                self.isBuffering = false
                self.errorMessage = error.localizedDescription
            }
        }
    }

    private func observe(item: AVPlayerItem) {
        item.publisher(for: \.status)
            .sink { [weak self] status in
                Task { @MainActor in
                    guard let self else { return }
                    switch status {
                    case .readyToPlay:
                        self.isBuffering = false
                        let itemDuration = item.duration.seconds
                        if itemDuration.isFinite, itemDuration > 0 {
                            self.duration = itemDuration
                        }
                    case .failed:
                        self.isBuffering = false
                        self.errorMessage = item.error?.localizedDescription
                            ?? "Der Titel konnte nicht geladen werden."
                    default:
                        break
                    }
                }
            }
            .store(in: &itemSubscriptions)
    }

    // MARK: - Observation

    private func observePlayer() {
        addPeriodicTimeObserver()

        player.publisher(for: \.timeControlStatus)
            .sink { [weak self] status in
                Task { @MainActor in
                    self?.isPlaying = (status == .playing)
                }
            }
            .store(in: &playerSubscriptions)

        let endObserver = NotificationCenter.default.addObserver(
            forName: .AVPlayerItemDidPlayToEndTime,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                self?.advance(by: 1)
            }
        }
        observers.append(endObserver)

        let failObserver = NotificationCenter.default.addObserver(
            forName: .AVPlayerItemFailedToPlayToEndTime,
            object: nil,
            queue: .main
        ) { [weak self] note in
            let message = (note.userInfo?[AVPlayerItemFailedToPlayToEndTimeErrorKey] as? Error)?.localizedDescription
            Task { @MainActor in
                self?.isBuffering = false
                self?.errorMessage = message ?? "Wiedergabe abgebrochen."
            }
        }
        observers.append(failObserver)
    }

    private func addPeriodicTimeObserver() {
        let interval = CMTime(seconds: 0.5, preferredTimescale: 600)
        timeObserver = player.addPeriodicTimeObserver(forInterval: interval, queue: .main) { [weak self] time in
            Task { @MainActor in
                guard let self, !self.isScrubbing else { return }
                let seconds = time.seconds
                if seconds.isFinite {
                    self.currentTime = max(seconds, 0)
                }
                let itemDuration = self.player.currentItem?.duration.seconds ?? 0
                if itemDuration.isFinite, itemDuration > 0 {
                    self.duration = itemDuration
                }
            }
        }
    }

    private func observeRemoteCommands() {
        let center = MPRemoteCommandCenter.shared()
        center.playCommand.isEnabled = true
        center.pauseCommand.isEnabled = true
        center.togglePlayPauseCommand.isEnabled = true
        center.nextTrackCommand.isEnabled = true
        center.previousTrackCommand.isEnabled = true
        center.changePlaybackPositionCommand.isEnabled = true

        center.playCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.resume() }
            return .success
        }
        center.pauseCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.pause() }
            return .success
        }
        center.togglePlayPauseCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.togglePlayPause() }
            return .success
        }
        center.nextTrackCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.next() }
            return .success
        }
        center.previousTrackCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.previous() }
            return .success
        }
        center.changePlaybackPositionCommand.addTarget { [weak self] event in
            guard let event = event as? MPChangePlaybackPositionCommandEvent else {
                return .commandFailed
            }
            let position = event.positionTime
            Task { @MainActor in self?.seek(to: position) }
            return .success
        }
    }

    private func observeSystemNotifications() {
        let interruption = NotificationCenter.default.addObserver(
            forName: AVAudioSession.interruptionNotification,
            object: AVAudioSession.sharedInstance(),
            queue: .main
        ) { [weak self] note in
            guard let raw = note.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt,
                  let type = AVAudioSession.InterruptionType(rawValue: raw) else { return }
            let optionsRaw = note.userInfo?[AVAudioSessionInterruptionOptionKey] as? UInt ?? 0
            let options = AVAudioSession.InterruptionOptions(rawValue: optionsRaw)

            Task { @MainActor in
                switch type {
                case .began:
                    self?.pause()
                case .ended:
                    if options.contains(.shouldResume) {
                        self?.resume()
                    }
                @unknown default:
                    break
                }
            }
        }
        observers.append(interruption)

        let routeChange = NotificationCenter.default.addObserver(
            forName: AVAudioSession.routeChangeNotification,
            object: AVAudioSession.sharedInstance(),
            queue: .main
        ) { [weak self] note in
            guard let raw = note.userInfo?[AVAudioSessionRouteChangeReasonKey] as? UInt,
                  let reason = AVAudioSession.RouteChangeReason(rawValue: raw) else { return }
            guard reason == .oldDeviceUnavailable else { return }
            Task { @MainActor in
                // Headphones unplugged: pause, as users expect.
                self?.pause()
            }
        }
        observers.append(routeChange)
    }

    private func activateSessionIfNeeded() {
        // Re-activating after a phone call or another app took the session.
        // Failure is non-fatal: playback simply stays silent until the user
        // interacts again.
        try? AVAudioSession.sharedInstance().setActive(true)
    }

    // MARK: - Artwork

    private func loadArtwork(for track: SCTrack) {
        guard let url = track.artworkURL(size: 500) else { return }
        artworkTask = Task { [weak self] in
            do {
                let (data, _) = try await URLSession.shared.data(from: url)
                guard !Task.isCancelled, let image = UIImage(data: data) else { return }
                self?.artwork = image
                NowPlaying.setArtwork(image)
            } catch {
                // Artwork is decorative: failures are ignored.
            }
        }
    }
}
