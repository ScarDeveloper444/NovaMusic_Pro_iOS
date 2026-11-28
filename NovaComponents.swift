import SwiftUI
import UIKit
import CoreImage
import CoreImage.CIFilterBuiltins

struct DynamicBackdrop: View {
    let artwork: UIImage?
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
        .animation(.easeInOut(duration: 1.2), value: artwork?.hash)
    }
}

struct AlbumCarousel: View {
    @EnvironmentObject private var player: MusicPlayer
    let tracks: [Track]
    let onSelect: (Track) -> Void
    @State private var dragOffset: CGFloat = 0

    private var currentIndex: Int {
        tracks.firstIndex { $0.id == player.currentTrack?.id } ?? 0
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
                                    if relative == 0 { onSelect(track) }
                                    else { onSelect(track) }
                                }
                                .animation(.spring(response: 0.58, dampingFraction: 0.78), value: player.currentTrack?.id)
                        }
                    }
                } else {
                    RoundedRectangle(cornerRadius: 32)
                        .fill(.ultraThinMaterial)
                        .frame(width: cardWidth, height: cardWidth + 58)
                        .overlay {
                            Image(systemName: "waveform")
                                .font(.system(size: 58, weight: .ultraLight))
                                .foregroundStyle(.white.opacity(0.75))
                        }
                        .overlay(RoundedRectangle(cornerRadius: 32).stroke(.white.opacity(0.22), lineWidth: 1))
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 12)
                    .onChanged { dragOffset = $0.translation.width }
                    .onEnded { value in
                        let threshold: CGFloat = 42
                        if value.translation.width < -threshold { player.next(in: tracks) }
                        if value.translation.width > threshold { player.previous(in: tracks) }
                        withAnimation(.spring(response: 0.42, dampingFraction: 0.72)) { dragOffset = 0 }
                    }
            )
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

    var body: some View {
        VStack(spacing: 16) {
            VStack(spacing: 6) {
                Slider(
                    value: Binding(get: { player.progress }, set: { player.seek(to: $0) }),
                    in: 0...max(player.duration, 1)
                )
                .tint(.white)
                HStack {
                    Text(timeString(player.progress))
                    Spacer()
                    Text(timeString(player.duration))
                }
                .font(.system(size: 11, weight: .medium, design: .rounded).monospacedDigit())
                .foregroundStyle(.white.opacity(0.62))
            }

            HStack(spacing: 0) {
                control("shuffle", size: 19) {}
                Spacer()
                control("backward.end.fill", size: 24) { player.previous(in: library.tracks) }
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
                control("forward.end.fill", size: 24) { player.next(in: library.tracks) }
                Spacer()
                control("repeat", size: 19) {}
            }
            .foregroundStyle(.white)
        }
    }

    private func control(_ symbol: String, size: CGFloat, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: size, weight: .semibold))
                .frame(width: 34, height: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func timeString(_ value: Double) -> String {
        guard value.isFinite else { return "0:00" }
        return String(format: "%d:%02d", Int(value) / 60, Int(value) % 60)
    }
}

struct MiniPlayer: View {
    @EnvironmentObject private var player: MusicPlayer
    let onTap: () -> Void

    var body: some View {
        Button(action: onTap) {
            HStack(spacing: 12) {
                artwork
                    .frame(width: 42, height: 42)
                    .clipShape(RoundedRectangle(cornerRadius: 9))
                VStack(alignment: .leading, spacing: 3) {
                    Text(player.currentTrack?.title ?? "")
                        .font(.system(size: 13, weight: .bold))
                        .lineLimit(1)
                    Text(player.currentTrack?.artist ?? "")
                        .font(.system(size: 11))
                        .foregroundStyle(.white.opacity(0.62))
                        .lineLimit(1)
                }
                Spacer()
                Image(systemName: player.isPlaying ? "pause.fill" : "play.fill")
                    .font(.system(size: 16, weight: .bold))
                    .padding(.horizontal, 8)
            }
            .padding(10)
            .background(.ultraThinMaterial, in: Capsule())
            .overlay(Capsule().stroke(.white.opacity(0.18), lineWidth: 1))
        }
        .buttonStyle(.plain)
    }

    @ViewBuilder private var artwork: some View {
        if let image = player.currentTrack?.artwork {
            Image(uiImage: image).resizable().scaledToFill()
        } else {
            RoundedRectangle(cornerRadius: 9).fill(.purple.gradient)
                .overlay(Image(systemName: "music.note"))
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
