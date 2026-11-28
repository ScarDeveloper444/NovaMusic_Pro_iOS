import SwiftUI
import UIKit
import UniformTypeIdentifiers
import CoreImage
import CoreImage.CIFilterBuiltins

func novaFormatTime(_ value: Double) -> String {
    guard value.isFinite, value >= 0 else { return "0:00" }
    let total = Int(value)
    let hours = total / 3600
    let mins = (total % 3600) / 60
    let secs = total % 60
    if hours > 0 {
        return String(format: "%d:%02d:%02d", hours, mins, secs)
    }
    return String(format: "%d:%02d", mins, secs)
}

@MainActor
final class DocumentPickerPresenter: NSObject, UIDocumentPickerDelegate {
    static let shared = DocumentPickerPresenter()
    private var onPick: (([URL]) -> Void)?

    func presentAudioPicker(onPick: @escaping ([URL]) -> Void) {
        self.onPick = onPick

        var types: [UTType] = [
            .audio,
            .mp3,
            .mpeg4Audio,
            .wav,
            .aiff,
            .movie,
            .mpeg4Movie,
            .quickTimeMovie
        ]
        if let flac = UTType(filenameExtension: "flac") { types.append(flac) }
        if let aac = UTType(filenameExtension: "aac") { types.append(aac) }
        if let m4a = UTType(filenameExtension: "m4a") { types.append(m4a) }
        if let alac = UTType(filenameExtension: "alac") { types.append(alac) }
        types.append(.data)

        let picker = UIDocumentPickerViewController(forOpeningContentTypes: types, asCopy: true)
        picker.allowsMultipleSelection = true
        picker.delegate = self

        guard let topVC = Self.topViewController() else {
            self.onPick = nil
            return
        }
        topVC.present(picker, animated: true)
    }

    nonisolated func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
        Task { @MainActor in
            let handler = self.onPick
            self.onPick = nil
            handler?(urls)
        }
    }

    nonisolated func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) {
        Task { @MainActor in
            self.onPick = nil
        }
    }

    private static func topViewController() -> UIViewController? {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        let keyWindow = scenes
            .flatMap(\.windows)
            .first(where: \.isKeyWindow) ?? scenes.first?.windows.first
        var top = keyWindow?.rootViewController
        while let presented = top?.presentedViewController {
            top = presented
        }
        return top
    }
}

struct DynamicBackdrop: View {
    let artwork: UIImage?
    var trackID: UUID? = nil
    @State private var drift = false

    private var palette: [Color] {
        guard let artwork, let colors = artwork.novaPalette else {
            return [
                Color(red: 0.12, green: 0.10, blue: 0.30),
                Color(red: 0.20, green: 0.13, blue: 0.42),
                Color(red: 0.04, green: 0.05, blue: 0.13)
            ]
        }
        return colors
    }

    var body: some View {
        ZStack {
            Color(red: 0.018, green: 0.02, blue: 0.055)
            GeometryReader { proxy in
                ZStack {
                    Ellipse()
                        .fill(palette[0].opacity(0.72))
                        .frame(width: proxy.size.width * 1.05, height: proxy.size.height * 0.42)
                        .blur(radius: 95)
                        .offset(x: drift ? -proxy.size.width * 0.24 : proxy.size.width * 0.18,
                                y: drift ? -proxy.size.height * 0.20 : -proxy.size.height * 0.02)
                    Ellipse()
                        .fill(palette[1].opacity(0.64))
                        .frame(width: proxy.size.width * 0.95, height: proxy.size.height * 0.48)
                        .blur(radius: 105)
                        .offset(x: drift ? proxy.size.width * 0.28 : -proxy.size.width * 0.20,
                                y: drift ? proxy.size.height * 0.22 : proxy.size.height * 0.42)
                    Ellipse()
                        .fill(palette[2].opacity(0.5))
                        .frame(width: proxy.size.width * 0.72, height: proxy.size.height * 0.32)
                        .blur(radius: 90)
                        .offset(x: drift ? -proxy.size.width * 0.12 : proxy.size.width * 0.20,
                                y: drift ? proxy.size.height * 0.55 : proxy.size.height * 0.68)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .clipped()
            }
            LinearGradient(
                colors: [.black.opacity(0.24), .clear, .black.opacity(0.56)],
                startPoint: .top,
                endPoint: .bottom
            )
            .ignoresSafeArea()
        }
        .onAppear {
            withAnimation(.easeInOut(duration: 12).repeatForever(autoreverses: true)) {
                drift = true
            }
        }
        .animation(.easeInOut(duration: 1.2), value: trackID)
    }
}

struct AlbumCarousel: View {
    @EnvironmentObject private var player: MusicPlayer
    let tracks: [Track]
    let onSelect: (Track) -> Void
    var onEmptyTap: (() -> Void)? = nil
    @State private var dragOffset: CGFloat = 0
    @State private var previewIndex: Int = 0

    private var currentIndex: Int {
        if let active = player.currentTrack,
           let index = tracks.firstIndex(where: { $0.id == active.id }) {
            return index
        }
        guard !tracks.isEmpty else { return 0 }
        return min(max(previewIndex, 0), tracks.count - 1)
    }

    var body: some View {
        GeometryReader { proxy in
            let cardWidth = min(proxy.size.width * 0.66, 268)
            ZStack {
                if !tracks.isEmpty {
                    ForEach(Array(tracks.enumerated()), id: \.element.id) { pair in
                        let index = pair.offset
                        let track = pair.element
                        let relative = relativePosition(index)
                        if abs(relative) <= 2 {
                            AlbumCoverCard(track: track, width: cardWidth)
                                .scaleEffect(relative == 0 ? 1 : 0.79 - abs(CGFloat(relative)) * 0.035)
                                .rotation3DEffect(.degrees(Double(relative) * -22), axis: (x: 0, y: 1, z: 0), perspective: 0.55)
                                .offset(x: CGFloat(relative) * cardWidth * 0.70 + dragOffset * 0.34,
                                        y: abs(CGFloat(relative)) * 13)
                                .opacity(relative == 0 ? 1 : 0.58 - Double(abs(relative)) * 0.12)
                                .blur(radius: relative == 0 ? 0 : 0.6)
                                .zIndex(Double(10 - abs(relative)))
                                .onTapGesture {
                                    previewIndex = index
                                    onSelect(track)
                                }
                                .animation(.spring(response: 0.58, dampingFraction: 0.78), value: currentIndex)
                        }
                    }
                } else {
                    Button {
                        onEmptyTap?()
                    } label: {
                        RoundedRectangle(cornerRadius: 32)
                            .fill(.ultraThinMaterial)
                            .frame(width: cardWidth, height: cardWidth + 58)
                            .overlay {
                                VStack(spacing: 14) {
                                    Image(systemName: "plus.circle")
                                        .font(.system(size: 52, weight: .ultraLight))
                                        .foregroundStyle(.white.opacity(0.85))
                                    Text("Toca para añadir música")
                                        .font(.system(size: 13, weight: .medium))
                                        .foregroundStyle(.white.opacity(0.65))
                                }
                            }
                            .overlay(RoundedRectangle(cornerRadius: 32).stroke(.white.opacity(0.22), lineWidth: 1))
                    }
                    .buttonStyle(.plain)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 12)
                    .onChanged { dragOffset = $0.translation.width }
                    .onEnded { value in
                        let threshold: CGFloat = 42
                        if !tracks.isEmpty {
                            if value.translation.width < -threshold {
                                if player.currentTrack != nil {
                                    player.next(in: tracks)
                                } else {
                                    previewIndex = (currentIndex + 1) % tracks.count
                                }
                            } else if value.translation.width > threshold {
                                if player.currentTrack != nil {
                                    player.previous(in: tracks)
                                } else {
                                    previewIndex = (currentIndex - 1 + tracks.count) % tracks.count
                                }
                            }
                        }
                        withAnimation(.spring(response: 0.42, dampingFraction: 0.72)) { dragOffset = 0 }
                    }
            )
            .onChange(of: player.currentTrack?.id) { _, newID in
                if let newID, let idx = tracks.firstIndex(where: { $0.id == newID }) {
                    previewIndex = idx
                }
            }
        }
    }

    private func relativePosition(_ index: Int) -> Int {
        guard !tracks.isEmpty else { return 0 }
        let count = tracks.count
        var delta = index - currentIndex
        if delta > count / 2 { delta -= count }
        if delta < -count / 2 { delta += count }
        return delta
    }
}

struct AlbumCoverCard: View {
    let track: Track
    let width: CGFloat

    var body: some View {
        VStack(spacing: 0) {
            Group {
                if let artwork = track.artwork {
                    Image(uiImage: artwork).resizable().scaledToFill()
                } else {
                    ZStack {
                        LinearGradient(colors: [.indigo, .purple, .black], startPoint: .topLeading, endPoint: .bottomTrailing)
                        Image(systemName: "music.note")
                            .font(.system(size: 58, weight: .ultraLight))
                            .foregroundStyle(.white.opacity(0.85))
                    }
                }
            }
            .frame(width: width - 14, height: width - 14)
            .clipShape(RoundedRectangle(cornerRadius: 24))
            .overlay(alignment: .bottom) {
                LinearGradient(colors: [.clear, .black.opacity(0.18)], startPoint: .center, endPoint: .bottom)
                    .clipShape(RoundedRectangle(cornerRadius: 24))
            }
            .overlay(alignment: .topTrailing) {
                if track.isFavorite {
                    Image(systemName: "heart.fill")
                        .font(.system(size: 12, weight: .bold))
                        .foregroundStyle(.pink)
                        .padding(7)
                        .background(.ultraThinMaterial, in: Circle())
                        .padding(10)
                }
            }

            VStack(spacing: 4) {
                Text(track.title)
                    .font(.system(size: 14, weight: .bold, design: .rounded))
                    .lineLimit(1)
                Text(track.artist)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(.white.opacity(0.68))
                    .lineLimit(1)
            }
            .padding(.horizontal, 12)
            .padding(.top, 11)
            Spacer(minLength: 0)
        }
        .padding(7)
        .frame(width: width, height: width + 66)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 31))
        .overlay(RoundedRectangle(cornerRadius: 31).stroke(.white.opacity(0.27), lineWidth: 1))
        .shadow(color: .black.opacity(0.28), radius: 28, y: 18)
    }
}

struct PlaybackControls: View {
    @EnvironmentObject private var player: MusicPlayer
    @EnvironmentObject private var library: MusicLibrary
    @State private var isDragging = false
    @State private var dragValue: Double = 0

    private var displayedProgress: Double {
        isDragging ? dragValue : player.progress
    }

    var body: some View {
        VStack(spacing: 16) {
            VStack(spacing: 6) {
                Slider(
                    value: Binding(
                        get: { displayedProgress },
                        set: { dragValue = $0 }
                    ),
                    in: 0...max(player.duration, 1),
                    onEditingChanged: { editing in
                        isDragging = editing
                        player.isUserScrubbing = editing
                        if editing {
                            dragValue = player.progress
                        } else {
                            player.seek(to: dragValue)
                        }
                    }
                )
                .tint(.white)

                HStack {
                    Text(novaFormatTime(displayedProgress))
                    Spacer()
                    Text(novaFormatTime(player.duration))
                }
                .font(.system(size: 11, weight: .medium, design: .rounded).monospacedDigit())
                .foregroundStyle(.white.opacity(0.62))
            }

            HStack(spacing: 0) {
                modeControl(
                    symbol: "shuffle",
                    isActive: player.isShuffleEnabled
                ) {
                    player.toggleShuffle()
                    UISelectionFeedbackGenerator().selectionChanged()
                }
                Spacer()
                control("backward.end.fill", size: 24) {
                    player.previous(in: library.tracks)
                    UIImpactFeedbackGenerator(style: .light).impactOccurred()
                }
                Spacer()
                Button {
                    withAnimation(.spring(response: 0.32, dampingFraction: 0.55)) {
                        player.togglePlayback()
                    }
                    UIImpactFeedbackGenerator(style: .medium).impactOccurred()
                } label: {
                    Image(systemName: player.isPlaying ? "pause.fill" : "play.fill")
                        .font(.system(size: 25, weight: .bold))
                        .contentTransition(.symbolEffect(.replace))
                        .foregroundStyle(.white)
                        .frame(width: 70, height: 70)
                        .background(.ultraThinMaterial, in: Circle())
                        .overlay(Circle().stroke(.white.opacity(0.2), lineWidth: 1))
                        .shadow(color: .black.opacity(0.22), radius: 18, y: 8)
                }
                .buttonStyle(.plain)
                Spacer()
                control("forward.end.fill", size: 24) {
                    player.next(in: library.tracks)
                    UIImpactFeedbackGenerator(style: .light).impactOccurred()
                }
                Spacer()
                modeControl(
                    symbol: player.repeatMode.icon,
                    isActive: player.repeatMode != .off
                ) {
                    player.cycleRepeatMode()
                    UISelectionFeedbackGenerator().selectionChanged()
                }
            }
            .foregroundStyle(.white)
        }
    }

    private func control(_ symbol: String, size: CGFloat, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: size, weight: .semibold))
                .frame(width: 40, height: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func modeControl(symbol: String, isActive: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 4) {
                Image(systemName: symbol)
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(isActive ? Color(red: 0.72, green: 0.56, blue: 1.0) : Color.white.opacity(0.62))
                Circle()
                    .fill(isActive ? Color(red: 0.72, green: 0.56, blue: 1.0) : Color.clear)
                    .frame(width: 4, height: 4)
            }
            .frame(width: 40, height: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

struct MiniPlayer: View {
    @EnvironmentObject private var player: MusicPlayer
    @EnvironmentObject private var library: MusicLibrary
    let onTap: () -> Void

    private var ratio: CGFloat {
        guard player.duration > 0 else { return 0 }
        return min(max(CGFloat(player.progress / player.duration), 0), 1)
    }

    var body: some View {
        HStack(spacing: 12) {
            Button(action: onTap) {
                HStack(spacing: 12) {
                    artwork
                        .frame(width: 42, height: 42)
                        .clipShape(RoundedRectangle(cornerRadius: 9))
                    VStack(alignment: .leading, spacing: 3) {
                        Text(player.currentTrack?.title ?? "")
                            .font(.system(size: 13, weight: .bold))
                            .foregroundStyle(.white)
                            .lineLimit(1)
                        Text(player.currentTrack?.artist ?? "")
                            .font(.system(size: 11))
                            .foregroundStyle(.white.opacity(0.62))
                            .lineLimit(1)
                    }
                    Spacer(minLength: 4)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            Button {
                player.togglePlayback()
                UIImpactFeedbackGenerator(style: .light).impactOccurred()
            } label: {
                Image(systemName: player.isPlaying ? "pause.fill" : "play.fill")
                    .font(.system(size: 16, weight: .bold))
                    .foregroundStyle(.white)
                    .frame(width: 34, height: 34)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(player.isPlaying ? "Pausar" : "Reproducir")

            Button {
                player.next(in: library.tracks)
                UIImpactFeedbackGenerator(style: .light).impactOccurred()
            } label: {
                Image(systemName: "forward.fill")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.85))
                    .frame(width: 30, height: 34)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Siguiente")
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
        .background(.ultraThinMaterial, in: Capsule())
        .overlay(alignment: .bottomLeading) {
            GeometryReader { geo in
                Capsule()
                    .fill(Color.white.opacity(0.65))
                    .frame(width: max(0, (geo.size.width - 40) * ratio), height: 2)
                    .padding(.leading, 20)
            }
            .frame(height: 2)
            .allowsHitTesting(false)
        }
        .overlay(Capsule().stroke(.white.opacity(0.18), lineWidth: 1))
    }

    @ViewBuilder private var artwork: some View {
        if let image = player.currentTrack?.artwork {
            Image(uiImage: image).resizable().scaledToFill()
        } else {
            RoundedRectangle(cornerRadius: 9).fill(.purple.gradient)
                .overlay(Image(systemName: "music.note").foregroundStyle(.white))
        }
    }
}

private extension UIImage {
    var novaPalette: [Color]? {
        guard let input = CIImage(image: self) else { return nil }
        let extent = input.extent
        let filter = CIFilter.areaAverage()
        filter.inputImage = input
        filter.extent = extent
        guard let output = filter.outputImage else { return nil }
        var rgba = [UInt8](repeating: 0, count: 4)
        let context = CIContext(options: [.workingColorSpace: NSNull()])
        context.render(output, toBitmap: &rgba, rowBytes: 4,
                       bounds: CGRect(x: 0, y: 0, width: 1, height: 1),
                       format: .RGBA8, colorSpace: CGColorSpaceCreateDeviceRGB())
        let base = UIColor(red: CGFloat(rgba[0]) / 255,
                           green: CGFloat(rgba[1]) / 255,
                           blue: CGFloat(rgba[2]) / 255, alpha: 1)
        let hsb = base.hsb
        let first = UIColor(hue: hsb.hue, saturation: min(hsb.saturation * 1.35 + 0.12, 1),
                            brightness: min(hsb.brightness * 1.3 + 0.08, 1), alpha: 1)
        let second = UIColor(hue: (hsb.hue + 0.12).truncatingRemainder(dividingBy: 1),
                             saturation: min(hsb.saturation * 1.1 + 0.18, 1),
                             brightness: min(hsb.brightness * 0.9 + 0.06, 1), alpha: 1)
        return [Color(first), Color(second), Color(base)]
    }
}

private extension UIColor {
    var hsb: (hue: CGFloat, saturation: CGFloat, brightness: CGFloat) {
        var h: CGFloat = 0, s: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        getHue(&h, saturation: &s, brightness: &b, alpha: &a)
        return (h, s, b)
    }
}
