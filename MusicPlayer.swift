import Foundation
import AVFoundation
import MediaPlayer
import UIKit

struct QueueItem: Identifiable, Equatable {
    let id: UUID
    var track: Track

    init(id: UUID = UUID(), track: Track) {
        self.id = id
        self.track = track
    }
}

enum RepeatMode: String, CaseIterable {
    case off, all, one

    var icon: String {
        switch self {
        case .off, .all: return "repeat"
        case .one: return "repeat.1"
        }
    }

    var label: String {
        switch self {
        case .off: return "Sin repetir"
        case .all: return "Repetir lista"
        case .one: return "Repetir canción"
        }
    }

    var next: RepeatMode {
        switch self {
        case .off: return .all
        case .all: return .one
        case .one: return .off
        }
    }
}

@MainActor
final class MusicPlayer: ObservableObject {
    @Published private(set) var currentTrack: Track?
    @Published private(set) var isPlaying = false
    @Published private(set) var progress: Double = 0
    @Published private(set) var duration: Double = 0

    @Published private(set) var queue: [QueueItem] = []
    @Published private(set) var currentQueueIndex: Int = 0
    @Published private(set) var isShuffleEnabled = false
    @Published private(set) var repeatMode: RepeatMode = .off
    @Published private(set) var playbackRate: Float = 1.0
    @Published private(set) var sleepTimerRemaining: TimeInterval?

    @Published var isUserScrubbing = false
    @Published var pauseOnRouteDisconnect: Bool {
        didSet { UserDefaults.standard.set(pauseOnRouteDisconnect, forKey: "nova.pauseOnRouteDisconnect") }
    }

    private var baseTracks: [Track] = []
    private var player: AVPlayer?
    private var timeObserver: Any?
    private var endObserver: NSObjectProtocol?
    private var interruptionObserver: NSObjectProtocol?
    private var routeObserver: NSObjectProtocol?
    private var removalObserver: NSObjectProtocol?
    private var sleepTimerTask: Task<Void, Never>?

    init() {
        if UserDefaults.standard.object(forKey: "nova.pauseOnRouteDisconnect") == nil {
            UserDefaults.standard.set(true, forKey: "nova.pauseOnRouteDisconnect")
        }
        self.pauseOnRouteDisconnect = UserDefaults.standard.bool(forKey: "nova.pauseOnRouteDisconnect")

        configureAudioSession()
        configureRemoteCommands()
        observeAudioSessionEvents()
        observeLibraryRemovals()
    }

    deinit {
        sleepTimerTask?.cancel()
    }

    func play(_ track: Track, in contextTracks: [Track]? = nil) {
        if let contextTracks, !contextTracks.isEmpty {
            baseTracks = contextTracks
            if isShuffleEnabled {
                var others = contextTracks.filter { $0.id != track.id }
                others.shuffle()
                queue = ([track] + others).map { QueueItem(track: $0) }
                currentQueueIndex = 0
            } else {
                queue = contextTracks.map { QueueItem(track: $0) }
                currentQueueIndex = queue.firstIndex(where: { $0.track.id == track.id }) ?? 0
            }
            startTrack(track)
            return
        }

        if currentTrack?.id == track.id, let player {
            configureAudioSession()
            if duration > 0 && progress >= duration - 0.25 {
                seek(to: 0)
            }
            player.play()
            if playbackRate != 1.0 { player.rate = playbackRate }
            isPlaying = true
            updateNowPlaying()
            return
        }

        if let index = queue.firstIndex(where: { $0.track.id == track.id }) {
            currentQueueIndex = index
        } else {
            if !baseTracks.contains(where: { $0.id == track.id }) {
                baseTracks.append(track)
            }
            queue = [QueueItem(track: track)]
            currentQueueIndex = 0
        }
        startTrack(track)
    }

    func playAll(_ tracks: [Track], shuffled: Bool = false) {
        guard !tracks.isEmpty else { return }
        isShuffleEnabled = shuffled
        if shuffled {
            let first = tracks.randomElement() ?? tracks[0]
            play(first, in: tracks)
        } else {
            play(tracks[0], in: tracks)
        }
    }

    func togglePlayback() {
        guard let player else {
            if let track = currentTrack ?? queue.first?.track {
                play(track)
            }
            return
        }
        if isPlaying {
            player.pause()
            isPlaying = false
        } else {
            configureAudioSession()
            if duration > 0 && progress >= duration - 0.25 {
                seek(to: 0)
            }
            player.play()
            if playbackRate != 1.0 { player.rate = playbackRate }
            isPlaying = true
        }
        updateNowPlaying()
    }

    func pause() {
        player?.pause()
        isPlaying = false
        updateNowPlaying()
    }

    func seek(to value: Double) {
        guard duration > 0 else { return }
        let clamped = min(max(value, 0), duration)
        player?.seek(to: CMTime(seconds: clamped, preferredTimescale: 600), toleranceBefore: .zero, toleranceAfter: .zero)
        progress = clamped
        updateNowPlaying()
    }

    func next(in fallbackTracks: [Track] = []) {
        if queue.isEmpty && !fallbackTracks.isEmpty {
            play(fallbackTracks[0], in: fallbackTracks)
            return
        }
        guard !queue.isEmpty else { return }
        let nextIndex = (currentQueueIndex + 1) % queue.count
        currentQueueIndex = nextIndex
        startTrack(queue[nextIndex].track)
    }

    func previous(in fallbackTracks: [Track] = []) {
        if queue.isEmpty && !fallbackTracks.isEmpty {
            play(fallbackTracks[0], in: fallbackTracks)
            return
        }
        guard !queue.isEmpty else { return }
        if progress > 3 {
            seek(to: 0)
            return
        }
        let prevIndex = (currentQueueIndex - 1 + queue.count) % queue.count
        currentQueueIndex = prevIndex
        startTrack(queue[prevIndex].track)
    }

    func toggleShuffle() {
        isShuffleEnabled.toggle()
        guard let current = currentTrack, !baseTracks.isEmpty else { return }
        if isShuffleEnabled {
            var remaining = baseTracks.filter { $0.id != current.id }
            remaining.shuffle()
            queue = ([current] + remaining).map { QueueItem(track: $0) }
            currentQueueIndex = 0
        } else {
            queue = baseTracks.map { QueueItem(track: $0) }
            currentQueueIndex = queue.firstIndex(where: { $0.track.id == current.id }) ?? 0
        }
        updateNowPlaying()
    }

    func cycleRepeatMode() {
        repeatMode = repeatMode.next
    }

    func playNext(_ track: Track) {
        guard currentTrack != nil, !queue.isEmpty else {
            play(track, in: [track])
            return
        }
        if !baseTracks.contains(where: { $0.id == track.id }) {
            baseTracks.append(track)
        }
        let insertIndex = min(currentQueueIndex + 1, queue.count)
        queue.insert(QueueItem(track: track), at: insertIndex)
        updateNowPlaying()
    }

    func enqueue(_ track: Track) {
        guard currentTrack != nil, !queue.isEmpty else {
            play(track, in: [track])
            return
        }
        if !baseTracks.contains(where: { $0.id == track.id }) {
            baseTracks.append(track)
        }
        queue.append(QueueItem(track: track))
        updateNowPlaying()
    }

    func jumpToQueueIndex(_ index: Int) {
        guard queue.indices.contains(index) else { return }
        currentQueueIndex = index
        startTrack(queue[index].track)
    }

    func removeFromQueue(at offsets: IndexSet) {
        let adjustedOffsets = offsets.filter { $0 != currentQueueIndex }
        guard !adjustedOffsets.isEmpty, queue.indices.contains(currentQueueIndex) else { return }
        let currentItemID = queue[currentQueueIndex].id
        for index in adjustedOffsets.sorted(by: >) {
            queue.remove(at: index)
        }
        if let newIndex = queue.firstIndex(where: { $0.id == currentItemID }) {
            currentQueueIndex = newIndex
        }
        updateNowPlaying()
    }

    func moveQueue(from source: IndexSet, to destination: Int) {
        guard queue.indices.contains(currentQueueIndex) else { return }
        let currentItemID = queue[currentQueueIndex].id
        queue.move(fromOffsets: source, toOffset: destination)
        if let newIndex = queue.firstIndex(where: { $0.id == currentItemID }) {
            currentQueueIndex = newIndex
        }
        updateNowPlaying()
    }

    func clearUpNext() {
        guard queue.indices.contains(currentQueueIndex) else { return }
        let currentItem = queue[currentQueueIndex]
        queue = [currentItem]
        currentQueueIndex = 0
        updateNowPlaying()
    }

    func setPlaybackRate(_ rate: Float) {
        playbackRate = rate
        if isPlaying {
            player?.rate = rate
        }
        updateNowPlaying()
    }

    func setSleepTimer(minutes: Int?) {
        sleepTimerTask?.cancel()
        sleepTimerTask = nil

        guard let minutes, minutes > 0 else {
            sleepTimerRemaining = nil
            return
        }

        sleepTimerRemaining = TimeInterval(minutes * 60)
        sleepTimerTask = Task { @MainActor [weak self] in
            while let self, let remaining = self.sleepTimerRemaining, remaining > 0 {
                try? await Task.sleep(for: .seconds(1))
                if Task.isCancelled { return }
                let updated = remaining - 1
                if updated <= 0 {
                    self.sleepTimerRemaining = nil
                    self.pause()
                    return
                } else {
                    self.sleepTimerRemaining = updated
                }
            }
        }
    }

    func syncLibraryUpdate(_ updatedTracks: [Track]) {
        let lookup = Dictionary(uniqueKeysWithValues: updatedTracks.map { ($0.id, $0) })
        baseTracks = baseTracks.compactMap { lookup[$0.id] }
        queue = queue.compactMap { item in
            guard let updated = lookup[item.track.id] else { return nil }
            return QueueItem(id: item.id, track: updated)
        }
        if let currentID = currentTrack?.id, let updatedCurrent = lookup[currentID] {
            currentTrack = updatedCurrent
            if let newIndex = queue.firstIndex(where: { $0.track.id == currentID }) {
                currentQueueIndex = newIndex
            }
            updateNowPlaying()
        }
    }

    // MARK: - Private Playback Core

    private func startTrack(_ track: Track) {
        removeObservers()
        configureAudioSession()

        currentTrack = track
        progress = 0
        duration = track.duration

        let item = AVPlayerItem(url: track.url)
        player = AVPlayer(playerItem: item)
        player?.play()
        if playbackRate != 1.0 {
            player?.rate = playbackRate
        }
        isPlaying = true

        addTimeObserver()
        endObserver = NotificationCenter.default.addObserver(
            forName: .AVPlayerItemDidPlayToEndTime,
            object: item,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                self?.handleTrackDidFinish()
            }
        }

        NotificationCenter.default.post(name: .novaTrackStarted, object: track.id)
        updateNowPlaying()
    }

    private func handleTrackDidFinish() {
        switch repeatMode {
        case .one:
            seek(to: 0)
            player?.play()
            if playbackRate != 1.0 { player?.rate = playbackRate }
            isPlaying = true
            updateNowPlaying()
        case .all:
            if !queue.isEmpty {
                let nextIndex = (currentQueueIndex + 1) % queue.count
                currentQueueIndex = nextIndex
                startTrack(queue[nextIndex].track)
            }
        case .off:
            if currentQueueIndex + 1 < queue.count {
                currentQueueIndex += 1
                startTrack(queue[currentQueueIndex].track)
            } else {
                isPlaying = false
                progress = duration
                updateNowPlaying()
            }
        }
    }

    private func handleTrackRemoved(_ trackID: UUID) {
        let wasPlayingCurrent = (currentTrack?.id == trackID)
        baseTracks.removeAll { $0.id == trackID }
        queue.removeAll { $0.track.id == trackID }

        if wasPlayingCurrent {
            removeObservers()
            player?.pause()
            player = nil
            isPlaying = false

            if !queue.isEmpty {
                let clampedIndex = min(currentQueueIndex, queue.count - 1)
                currentQueueIndex = clampedIndex
                startTrack(queue[clampedIndex].track)
            } else {
                currentTrack = nil
                progress = 0
                duration = 0
                currentQueueIndex = 0
                MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
            }
        } else if let currentID = currentTrack?.id,
                  let idx = queue.firstIndex(where: { $0.track.id == currentID }) {
            currentQueueIndex = idx
        }
    }

    private func configureAudioSession() {
        do {
            try AVAudioSession.sharedInstance().setCategory(.playback, mode: .default)
            try AVAudioSession.sharedInstance().setActive(true)
        } catch {
            print("Nova audio session error: \(error)")
        }
    }

    private func observeAudioSessionEvents() {
        interruptionObserver = NotificationCenter.default.addObserver(
            forName: AVAudioSession.interruptionNotification,
            object: nil,
            queue: .main
        ) { [weak self] notification in
            let typeRaw = notification.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt
            let optionsRaw = notification.userInfo?[AVAudioSessionInterruptionOptionKey] as? UInt
            Task { @MainActor [weak self] in
                guard let self, let typeRaw,
                      let type = AVAudioSession.InterruptionType(rawValue: typeRaw) else { return }
                switch type {
                case .began:
                    self.player?.pause()
                    self.isPlaying = false
                    self.updateNowPlaying()
                case .ended:
                    if let optionsRaw {
                        let options = AVAudioSession.InterruptionOptions(rawValue: optionsRaw)
                        if options.contains(.shouldResume) {
                            self.configureAudioSession()
                            self.player?.play()
                            if self.playbackRate != 1.0 { self.player?.rate = self.playbackRate }
                            self.isPlaying = true
                            self.updateNowPlaying()
                        }
                    }
                @unknown default:
                    break
                }
            }
        }

        routeObserver = NotificationCenter.default.addObserver(
            forName: AVAudioSession.routeChangeNotification,
            object: nil,
            queue: .main
        ) { [weak self] notification in
            let reasonRaw = notification.userInfo?[AVAudioSessionRouteChangeReasonKey] as? UInt
            Task { @MainActor [weak self] in
                guard let self, self.pauseOnRouteDisconnect, let reasonRaw,
                      let reason = AVAudioSession.RouteChangeReason(rawValue: reasonRaw) else { return }
                if reason == .oldDeviceUnavailable && self.isPlaying {
                    self.pause()
                }
            }
        }
    }

    private func observeLibraryRemovals() {
        removalObserver = NotificationCenter.default.addObserver(
            forName: .novaTrackRemoved,
            object: nil,
            queue: .main
        ) { [weak self] notification in
            let removedID = notification.object as? UUID
            Task { @MainActor [weak self] in
                guard let self, let removedID else { return }
                self.handleTrackRemoved(removedID)
            }
        }
    }

    private func addTimeObserver() {
        let interval = CMTime(seconds: 0.25, preferredTimescale: 600)
        timeObserver = player?.addPeriodicTimeObserver(forInterval: interval, queue: .main) { [weak self] time in
            Task { @MainActor in
                guard let self else { return }
                let seconds = time.seconds
                if seconds.isFinite && !self.isUserScrubbing {
                    self.progress = seconds
                }
                if let itemDuration = self.player?.currentItem?.duration.seconds,
                   itemDuration.isFinite, itemDuration > 0 {
                    self.duration = itemDuration
                }
                self.updateNowPlaying()
            }
        }
    }

    private func removeObservers() {
        if let timeObserver, let player { player.removeTimeObserver(timeObserver) }
        timeObserver = nil
        if let endObserver { NotificationCenter.default.removeObserver(endObserver) }
        endObserver = nil
    }

    private func updateNowPlaying() {
        guard let track = currentTrack else { return }
        var info: [String: Any] = [
            MPMediaItemPropertyTitle: track.title,
            MPMediaItemPropertyArtist: track.artist,
            MPMediaItemPropertyAlbumTitle: track.album,
            MPMediaItemPropertyPlaybackDuration: duration,
            MPNowPlayingInfoPropertyElapsedPlaybackTime: progress,
            MPNowPlayingInfoPropertyPlaybackRate: isPlaying ? Double(playbackRate) : 0.0,
            MPNowPlayingInfoPropertyPlaybackQueueCount: queue.count,
            MPNowPlayingInfoPropertyPlaybackQueueIndex: currentQueueIndex
        ]
        if let image = track.artwork {
            info[MPMediaItemPropertyArtwork] = MPMediaItemArtwork(boundsSize: image.size) { _ in image }
        }
        MPNowPlayingInfoCenter.default().nowPlayingInfo = info
    }

    private func configureRemoteCommands() {
        let center = MPRemoteCommandCenter.shared()
        center.playCommand.isEnabled = true
        center.pauseCommand.isEnabled = true
        center.togglePlayPauseCommand.isEnabled = true
        center.nextTrackCommand.isEnabled = true
        center.previousTrackCommand.isEnabled = true
        center.changePlaybackPositionCommand.isEnabled = true

        center.playCommand.addTarget { [weak self] _ in
            Task { @MainActor in
                guard let self else { return }
                self.configureAudioSession()
                self.player?.play()
                if self.playbackRate != 1.0 { self.player?.rate = self.playbackRate }
                self.isPlaying = true
                self.updateNowPlaying()
            }
            return .success
        }
        center.pauseCommand.addTarget { [weak self] _ in
            Task { @MainActor in
                self?.pause()
            }
            return .success
        }
        center.togglePlayPauseCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.togglePlayback() }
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
            guard let posEvent = event as? MPChangePlaybackPositionCommandEvent else {
                return .commandFailed
            }
            let targetTime = posEvent.positionTime
            Task { @MainActor in
                self?.seek(to: targetTime)
            }
            return .success
        }
    }
}
