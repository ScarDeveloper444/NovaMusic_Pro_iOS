import SwiftUI

struct LibraryScreen: View {
    @EnvironmentObject private var library: MusicLibrary
    let onPlay: (Track) -> Void
    @State private var query = ""

    private var filtered: [Track] {
        guard !query.isEmpty else { return library.tracks }
        return library.tracks.filter {
            $0.title.localizedCaseInsensitiveContains(query) ||
            $0.artist.localizedCaseInsensitiveContains(query) ||
            $0.album.localizedCaseInsensitiveContains(query)
        }
    }

    var body: some View {
        VStack(spacing: 18) {
            HStack {
                Image(systemName: "magnifyingglass").foregroundStyle(.white.opacity(0.55))
                TextField("Buscar en tu música...", text: $query)
                    .font(.system(size: 14))
            }
            .padding(14)
            .background(.ultraThinMaterial, in: Capsule())
            .overlay(Capsule().stroke(.white.opacity(0.12), lineWidth: 1))

            HStack {
                Text("CANCIONES")
                    .font(.system(size: 10, weight: .bold))
                    .tracking(2.2)
                    .foregroundStyle(.white.opacity(0.55))
                Spacer()
                Text("\(filtered.count) pistas")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(.white.opacity(0.55))
            }

            if filtered.isEmpty {
                ContentUnavailableView(
                    "Tu biblioteca está vacía",
                    systemImage: "music.note.list",
                    description: Text("Añade archivos MP3 para verlos aquí.")
                )
                .foregroundStyle(.white)
            } else {
                ScrollView(showsIndicators: false) {
                    LazyVStack(spacing: 9) {
                        ForEach(filtered) { track in
                            Button { onPlay(track) } label: {
                                HStack(spacing: 13) {
                                    trackArtwork(track)
                                        .frame(width: 54, height: 54)
                                        .clipShape(RoundedRectangle(cornerRadius: 12))
                                    VStack(alignment: .leading, spacing: 4) {
                                        Text(track.title)
                                            .font(.system(size: 14, weight: .semibold))
                                            .foregroundStyle(.white)
                                            .lineLimit(1)
                                        Text(track.artist)
                                            .font(.system(size: 12))
                                            .foregroundStyle(.white.opacity(0.58))
                                            .lineLimit(1)
                                    }
                                    Spacer()
                                    Image(systemName: "ellipsis")
                                        .foregroundStyle(.white.opacity(0.55))
                                }
                                .padding(10)
                                .background(.white.opacity(0.055), in: RoundedRectangle(cornerRadius: 17))
                            }
                            .buttonStyle(.plain)
                            .contextMenu {
                                Button(role: .destructive) { library.remove(track) } label: {
                                    Label("Eliminar canción", systemImage: "trash")
                                }
                            }
                        }
                    }
                }
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 22)
        .padding(.top, 18)
    }

    @ViewBuilder private func trackArtwork(_ track: Track) -> some View {
        if let image = track.artwork {
            Image(uiImage: image).resizable().scaledToFill()
        } else {
            RoundedRectangle(cornerRadius: 12).fill(.purple.gradient)
                .overlay(Image(systemName: "music.note").foregroundStyle(.white))
        }
    }
}

struct ImportScreen: View {
    @EnvironmentObject private var library: MusicLibrary
    let onImport: () -> Void

    var body: some View {
        VStack(spacing: 22) {
            Spacer()
            Image(systemName: "waveform.badge.plus")
                .font(.system(size: 48, weight: .light))
                .foregroundStyle(.white)
                .symbolEffect(.pulse, options: .repeating)
            Text("Tu música vive aquí.")
                .font(.system(size: 25, weight: .bold, design: .rounded))
            Text("Añade tus archivos MP3 desde Archivos.\nNova los guardará en este iPhone.")
                .font(.system(size: 14))
                .multilineTextAlignment(.center)
                .foregroundStyle(.white.opacity(0.65))
                .lineSpacing(5)
            Button(action: onImport) {
                Label(library.isImporting ? "Importando..." : "Seleccionar archivos MP3",
                      systemImage: "plus")
                    .font(.system(size: 15, weight: .bold))
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 18)
                    .background(LinearGradient(colors: [.purple, .blue], startPoint: .leading, endPoint: .trailing),
                                in: Capsule())
                    .shadow(color: .purple.opacity(0.35), radius: 22, y: 9)
            }
            .disabled(library.isImporting)
            Spacer()
            Text("Solo archivos MP3 seleccionados por ti")
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(.white.opacity(0.45))
                .padding(.bottom, 24)
        }
        .padding(.horizontal, 28)
    }
}

struct SettingsScreen: View {
    var body: some View {
        VStack(spacing: 12) {
            settingsRow("Diseño dinámico", detail: "Colores según la portada", icon: "sparkles")
            settingsRow("Audio", detail: "Reproducción local MP3", icon: "waveform")
            settingsRow("Privacidad", detail: "Tu música permanece en el iPhone", icon: "lock.shield")
            settingsRow("Nova", detail: "Versión inicial", icon: "info.circle")
            Spacer()
        }
        .padding(.horizontal, 22)
        .padding(.top, 20)
    }

    private func settingsRow(_ title: String, detail: String, icon: String) -> some View {
        HStack(spacing: 14) {
            Image(systemName: icon)
                .font(.system(size: 18))
                .frame(width: 42, height: 42)
                .background(.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 13))
            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(.system(size: 14, weight: .semibold))
                Text(detail).font(.system(size: 11)).foregroundStyle(.white.opacity(0.55))
            }
            Spacer()
            Image(systemName: "chevron.right").font(.system(size: 11, weight: .bold)).foregroundStyle(.white.opacity(0.4))
        }
        .padding(13)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 18))
        .overlay(RoundedRectangle(cornerRadius: 18).stroke(.white.opacity(0.1), lineWidth: 1))
    }
}

struct NowPlayingScreen: View {
    @EnvironmentObject private var player: MusicPlayer
    @EnvironmentObject private var library: MusicLibrary
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        ZStack {
            DynamicBackdrop(artwork: player.currentTrack?.artwork).ignoresSafeArea()
            VStack(spacing: 25) {
                Capsule().fill(.white.opacity(0.28)).frame(width: 38, height: 5).padding(.top, 12)
                HStack {
                    Button { dismiss() } label: { Image(systemName: "chevron.down").font(.system(size: 18, weight: .semibold)) }
                    Spacer()
                    Text("REPRODUCIENDO AHORA").font(.system(size: 10, weight: .bold)).tracking(2)
                    Spacer()
                    Image(systemName: "ellipsis").font(.system(size: 18, weight: .semibold))
                }
                .foregroundStyle(.white.opacity(0.8))
                .padding(.horizontal, 26)

                Spacer(minLength: 0)
                if let track = player.currentTrack {
                    AlbumCoverCard(track: track, width: 290)
                        .scaleEffect(1.04)
                        .shadow(color: .black.opacity(0.35), radius: 35, y: 20)
                    VStack(spacing: 6) {
                        Text(track.title).font(.system(size: 24, weight: .bold, design: .rounded)).lineLimit(1)
                        Text(track.artist).font(.system(size: 15)).foregroundStyle(.white.opacity(0.65))
                    }
                    .padding(.horizontal, 25)
                    PlaybackControls().padding(.horizontal, 28)
                } else {
                    Text("Selecciona una canción").foregroundStyle(.white.opacity(0.7))
                }
                Spacer(minLength: 0)
            }
        }
    }
}
