import Foundation
import AVFoundation
import MediaPlayer
import UIKit

@MainActor
final class MusicPlayer: ObservableObject {
    @Published private(set) var currentTrack: Track?
    @Published private(set) var isPlaying = false
    @Published private(set) var progress: Double = 0
    @Published private(set) var duration: Double = 0

    private var player: AVPlayer?
    private var timeObserver: Any?
    private var endObserver: NSObjectProtocol?

    init() {
        configureAudioSession()
        configureRemoteCommands()
    }

    func play(_ track: Track) {
        if currentTrack?.id == track.id, let player {
            player.play()
            isPlaying = true
            updateNowPlaying()
            return
        }

        removeObservers()
        currentTrack = track
        progress = 0
        duration = track.duration

        let item = AVPlayerItem(url: track.url)
        player = AVPlayer(playerItem: item)
        player?.play()
        isPlaying = true
        addTimeObserver()
        endObserver = NotificationCenter.default.addObserver(
            forName: .AVPlayerItemDidPlayToEndTime,
            object: item,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                self?.isPlaying = false
                self?.progress = self?.duration ?? 0
                self?.updateNowPlaying()
            }
        }
        updateNowPlaying()
    }

    func togglePlayback() {
        guard let player else { return }
        if isPlaying {
            player.pause()
            isPlaying = false
        } else {
            if duration > 0 && progress >= duration - 0.25 { seek(to: 0) }
            player.play()
            isPlaying = true
        }
        updateNowPlaying()
    }

    func seek(to value: Double) {
        guard duration > 0 else { return }
        let clamped = min(max(value, 0), duration)
        player?.seek(to: CMTime(seconds: clamped, preferredTimescale: 600))
        progress = clamped
        updateNowPlaying()
    }

    func next(in tracks: [Track]) {
        guard !tracks.isEmpty else { return }
        let index = tracks.firstIndex { $0.id == currentTrack?.id } ?? -1
        play(tracks[(index + 1) % tracks.count])
    }

    func previous(in tracks: [Track]) {
        guard !tracks.isEmpty else { return }
        if progress > 3 { seek(to: 0); return }
        let index = tracks.firstIndex { $0.id == currentTrack?.id } ?? 0
        play(tracks[(index - 1 + tracks.count) % tracks.count])
    }

    private func configureAudioSession() {
        do {
            try AVAudioSession.sharedInstance().setCategory(.playback, mode: .default)
            try AVAudioSession.sharedInstance().setActive(true)
        } catch { print("Nova audio session: \(error)") }
    }

    private func addTimeObserver() {
        let interval = CMTime(seconds: 0.25, preferredTimescale: 600)
        timeObserver = player?.addPeriodicTimeObserver(forInterval: interval, queue: .main) { [weak self] time in
            Task { @MainActor in
                guard let self else { return }
                let seconds = time.seconds
                if seconds.isFinite { self.progress = seconds }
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
            MPNowPlayingInfoPropertyPlaybackRate: isPlaying ? 1.0 : 0.0
        ]
        if let image = track.artwork {
            info[MPMediaItemPropertyArtwork] = MPMediaItemArtwork(boundsSize: image.size) { _ in image }
        }
        MPNowPlayingInfoCenter.default().nowPlayingInfo = info
    }

    private func configureRemoteCommands() {
        let center = MPRemoteCommandCenter.shared()
        center.playCommand.addTarget { [weak self] _ in
            Task { @MainActor in
                self?.player?.play()
                self?.isPlaying = true
                self?.updateNowPlaying()
            }
            return .success
        }
        center.pauseCommand.addTarget { [weak self] _ in
            Task { @MainActor in
                self?.player?.pause()
                self?.isPlaying = false
                self?.updateNowPlaying()
            }
            return .success
        }
        center.togglePlayPauseCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.togglePlayback() }
            return .success
        }
        center.nextTrackCommand.addTarget { [weak self] _ in
            Task { @MainActor in
                guard let self, let current = self.currentTrack else { return }
                // El siguiente/anterior se gestiona desde la interfaz; el comando remoto
                // se habilitará al conectar la cola completa.
                _ = current
            }
            return .success
        }
    }
}
