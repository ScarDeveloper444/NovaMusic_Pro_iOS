import SwiftUI
import PhotosUI

enum LibrarySection: String, CaseIterable, Identifiable {
    case all = "Todas"
    case favorites = "Favoritas"
    case playlists = "Playlists"
    var id: String { rawValue }
}

private enum LibraryModal: Identifiable {
    case editTrack(Track)
    case pickPlaylist(Track)
    case playlistDetail(UUID)

    var id: String {
        switch self {
        case .editTrack(let track): return "edit-\(track.id)"
        case .pickPlaylist(let track): return "pick-\(track.id)"
        case .playlistDetail(let id): return "detail-\(id)"
        }
    }
}

private enum NowPlayingModal: Identifiable {
    case queue
    case pickPlaylist(Track)
    case editTrack(Track)

    var id: String {
        switch self {
        case .queue: return "queue"
        case .pickPlaylist(let track): return "np-pick-\(track.id)"
        case .editTrack(let track): return "np-edit-\(track.id)"
        }
    }
}

struct PickedVideoItem: Transferable, Sendable {
    let url: URL
    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(contentType: .movie) { item in
            SentTransferredFile(item.url)
        } importing: { received in
            let ext = received.file.pathExtension.isEmpty ? "mov" : received.file.pathExtension
            let copy = FileManager.default.temporaryDirectory
                .appendingPathComponent("\(UUID().uuidString).\(ext)")
            try FileManager.default.copyItem(at: received.file, to: copy)
            return Self(url: copy)
        }
    }
}

struct LibraryScreen: View {
    @EnvironmentObject private var library: MusicLibrary
    @EnvironmentObject private var player: MusicPlayer
    let onPlay: (Track, [Track]) -> Void
    let onImport: () -> Void

    @State private var query = ""
    @State private var section: LibrarySection = .all
    @State private var sortOrder: LibrarySortOrder = .recent
    @State private var activeModal: LibraryModal?
    @State private var showNewPlaylistAlert = false
    @State private var newPlaylistName = ""
    @State private var renamingPlaylist: Playlist?
    @State private var renameText = ""

    private var filteredTracks: [Track] {
        library.sortedTracks(
            filterFavorites: section == .favorites,
            sortOrder: sortOrder,
            query: query
        )
    }

    private var filteredPlaylists: [Playlist] {
        guard !query.isEmpty else { return library.playlists }
        return library.playlists.filter { $0.name.localizedCaseInsensitiveContains(query) }
    }

    var body: some View {
        VStack(spacing: 14) {
            HStack {
                Image(systemName: "magnifyingglass").foregroundStyle(.white.opacity(0.55))
                TextField(section == .playlists ? "Buscar playlists..." : "Buscar en tu música...", text: $query)
                    .font(.system(size: 14))
                if !query.isEmpty {
                    Button { query = "" } label: {
                        Image(systemName: "xmark.circle.fill").foregroundStyle(.white.opacity(0.45))
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(13)
            .background(.ultraThinMaterial, in: Capsule())
            .overlay(Capsule().stroke(.white.opacity(0.12), lineWidth: 1))

            HStack(spacing: 8) {
                ForEach(LibrarySection.allCases) { item in
                    Button {
                        withAnimation(.spring(response: 0.35, dampingFraction: 0.8)) {
                            section = item
                        }
                    } label: {
                        Text(item.rawValue)
                            .font(.system(size: 12, weight: section == item ? .bold : .medium))
                            .foregroundStyle(section == item ? Color.white : Color.white.opacity(0.6))
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 9)
                            .background(
                                section == item ? Color.white.opacity(0.16) : Color.white.opacity(0.05),
                                in: Capsule()
                            )
                            .overlay(Capsule().stroke(.white.opacity(section == item ? 0.25 : 0.08), lineWidth: 1))
                    }
                    .buttonStyle(.plain)
                }
            }

            if section == .playlists {
                playlistsContent
            } else {
                tracksContent
            }
        }
        .padding(.horizontal, 22)
        .padding(.top, 14)
        .sheet(item: $activeModal) { modal in
            switch modal {
            case .editTrack(let track):
                TrackMetadataSheet(track: track)
            case .pickPlaylist(let track):
                PlaylistPickerSheet(track: track)
            case .playlistDetail(let pid):
                PlaylistDetailSheet(playlistID: pid, onPlay: onPlay)
            }
        }
        .alert("Nueva playlist", isPresented: $showNewPlaylistAlert) {
            TextField("Nombre de la playlist", text: $newPlaylistName)
            Button("Cancelar", role: .cancel) { newPlaylistName = "" }
            Button("Crear") {
                library.createPlaylist(name: newPlaylistName)
                newPlaylistName = ""
            }
        }
        .alert("Renombrar playlist", isPresented: Binding(
            get: { renamingPlaylist != nil },
            set: { if !$0 { renamingPlaylist = nil } }
        )) {
            TextField("Nuevo nombre", text: $renameText)
            Button("Cancelar", role: .cancel) { renamingPlaylist = nil }
            Button("Guardar") {
                if let playlist = renamingPlaylist {
                    library.renamePlaylist(playlist, to: renameText)
                }
                renamingPlaylist = nil
            }
        }
    }

    private var tracksContent: some View {
        VStack(spacing: 12) {
            HStack {
                Text(section == .favorites ? "FAVORITAS" : "CANCIONES")
                    .font(.system(size: 10, weight: .bold))
                    .tracking(2.2)
                    .foregroundStyle(.white.opacity(0.55))

                Text("• \(filteredTracks.count)")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(.white.opacity(0.5))

                Spacer()

                Menu {
                    ForEach(LibrarySortOrder.allCases) { order in
                        Button {
                            sortOrder = order
                        } label: {
                            if sortOrder == order {
                                Label(order.rawValue, systemImage: "checkmark")
                            } else {
                                Text(order.rawValue)
                            }
                        }
                    }
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "arrow.up.arrow.down")
                        Text(sortOrder.rawValue)
                    }
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.75))
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .background(.white.opacity(0.08), in: Capsule())
                }
            }

            if !filteredTracks.isEmpty {
                HStack(spacing: 10) {
                    Button {
                        player.playAll(filteredTracks, shuffled: false)
                    } label: {
                        Label("Reproducir", systemImage: "play.fill")
                            .font(.system(size: 12, weight: .bold))
                            .foregroundStyle(.white)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 10)
                            .background(.white.opacity(0.12), in: Capsule())
                            .overlay(Capsule().stroke(.white.opacity(0.16), lineWidth: 1))
                    }
                    .buttonStyle(.plain)

                    Button {
                        player.playAll(filteredTracks, shuffled: true)
                    } label: {
                        Label("Aleatorio", systemImage: "shuffle")
                            .font(.system(size: 12, weight: .bold))
                            .foregroundStyle(.white)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 10)
                            .background(Color(red: 0.48, green: 0.30, blue: 0.85).opacity(0.55), in: Capsule())
                            .overlay(Capsule().stroke(.white.opacity(0.18), lineWidth: 1))
                    }
                    .buttonStyle(.plain)
                }
            }

            if filteredTracks.isEmpty {
                Spacer()
                VStack(spacing: 14) {
                    ContentUnavailableView(
                        section == .favorites ? "Sin canciones favoritas" : "Tu biblioteca está vacía",
                        systemImage: section == .favorites ? "heart" : "music.note.list",
                        description: Text(section == .favorites
                            ? "Toca el corazón en cualquier canción para guardarla aquí."
                            : "Añade archivos de audio (MP3, M4A, FLAC, WAV) o videos para escucharlos aquí.")
                    )
                    .foregroundStyle(.white)

                    if section == .all {
                        Button(action: onImport) {
                            Label("Añadir canciones", systemImage: "plus")
                                .font(.system(size: 14, weight: .bold))
                                .foregroundStyle(.white)
                                .padding(.horizontal, 22)
                                .padding(.vertical, 12)
                                .background(Color(red: 0.48, green: 0.30, blue: 0.85).opacity(0.7), in: Capsule())
                        }
                        .buttonStyle(.plain)
                    }
                }
                Spacer()
            } else {
                ScrollView(showsIndicators: false) {
                    LazyVStack(spacing: 9) {
                        ForEach(filteredTracks) { track in
                            TrackRow(
                                track: track,
                                isCurrent: player.currentTrack?.id == track.id,
                                isPlaying: player.isPlaying && player.currentTrack?.id == track.id,
                                onTap: { onPlay(track, filteredTracks) },
                                onPlayNext: {
                                    player.playNext(track)
                                    library.notify("Se reproducirá a continuación.")
                                },
                                onEnqueue: {
                                    player.enqueue(track)
                                    library.notify("Añadida a la cola.")
                                },
                                onToggleFavorite: { library.toggleFavorite(track) },
                                onAddToPlaylist: { activeModal = .pickPlaylist(track) },
                                onEdit: { activeModal = .editTrack(track) },
                                onDelete: { library.remove(track) }
                            )
                        }
                    }
                    .padding(.bottom, 12)
                }
            }
        }
    }

    private var playlistsContent: some View {
        VStack(spacing: 12) {
            HStack {
                Text("PLAYLISTS")
                    .font(.system(size: 10, weight: .bold))
                    .tracking(2.2)
                    .foregroundStyle(.white.opacity(0.55))
                Spacer()
                Button {
                    newPlaylistName = ""
                    showNewPlaylistAlert = true
                } label: {
                    Label("Nueva", systemImage: "plus")
                        .font(.system(size: 12, weight: .bold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 7)
                        .background(Color(red: 0.48, green: 0.30, blue: 0.85).opacity(0.65), in: Capsule())
                        .overlay(Capsule().stroke(.white.opacity(0.2), lineWidth: 1))
                }
                .buttonStyle(.plain)
            }

            if filteredPlaylists.isEmpty {
                Spacer()
                ContentUnavailableView(
                    "Sin playlists",
                    systemImage: "music.note.house",
                    description: Text("Crea tu primera playlist para organizar tu música.")
                )
                .foregroundStyle(.white)
                Spacer()
            } else {
                ScrollView(showsIndicators: false) {
                    LazyVStack(spacing: 10) {
                        ForEach(filteredPlaylists) { playlist in
                            let playlistTracks = library.tracks(in: playlist)
                            Button {
                                activeModal = .playlistDetail(playlist.id)
                            } label: {
                                HStack(spacing: 13) {
                                    playlistCover(tracks: playlistTracks)
                                        .frame(width: 54, height: 54)
                                        .clipShape(RoundedRectangle(cornerRadius: 12))
                                    VStack(alignment: .leading, spacing: 4) {
                                        Text(playlist.name)
                                            .font(.system(size: 15, weight: .semibold))
                                            .foregroundStyle(.white)
                                            .lineLimit(1)
                                        Text("\(playlistTracks.count) canciones")
                                            .font(.system(size: 12))
                                            .foregroundStyle(.white.opacity(0.58))
                                    }
                                    Spacer()
                                    Menu {
                                        Button {
                                            if !playlistTracks.isEmpty {
                                                player.playAll(playlistTracks, shuffled: false)
                                            }
                                        } label: {
                                            Label("Reproducir", systemImage: "play.fill")
                                        }
                                        .disabled(playlistTracks.isEmpty)

                                        Button {
                                            if !playlistTracks.isEmpty {
                                                player.playAll(playlistTracks, shuffled: true)
                                            }
                                        } label: {
                                            Label("Reproducir en aleatorio", systemImage: "shuffle")
                                        }
                                        .disabled(playlistTracks.isEmpty)

                                        Button {
                                            renameText = playlist.name
                                            renamingPlaylist = playlist
                                        } label: {
                                            Label("Renombrar", systemImage: "pencil")
                                        }

                                        Button(role: .destructive) {
                                            library.deletePlaylist(playlist)
                                        } label: {
                                            Label("Eliminar playlist", systemImage: "trash")
                                        }
                                    } label: {
                                        Image(systemName: "ellipsis")
                                            .foregroundStyle(.white.opacity(0.65))
                                            .frame(width: 34, height: 34)
                                            .contentShape(Rectangle())
                                    }
                                }
                                .padding(10)
                                .background(.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 17))
                                .overlay(RoundedRectangle(cornerRadius: 17).stroke(.white.opacity(0.08), lineWidth: 1))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.bottom, 12)
                }
            }
        }
    }

    @ViewBuilder private func playlistCover(tracks: [Track]) -> some View {
        if let artwork = tracks.first?.artwork {
            Image(uiImage: artwork).resizable().scaledToFill()
        } else {
            LinearGradient(colors: [.purple, .indigo], startPoint: .topLeading, endPoint: .bottomTrailing)
                .overlay(Image(systemName: "music.note.list").foregroundStyle(.white))
        }
    }
}

struct TrackRow: View {
    let track: Track
    let isCurrent: Bool
    let isPlaying: Bool
    let onTap: () -> Void
    let onPlayNext: () -> Void
    let onEnqueue: () -> Void
    let onToggleFavorite: () -> Void
    let onAddToPlaylist: () -> Void
    let onEdit: () -> Void
    let onDelete: () -> Void

    var body: some View {
        HStack(spacing: 13) {
            Button(action: onTap) {
                HStack(spacing: 13) {
                    trackArtwork
                        .frame(width: 54, height: 54)
                        .clipShape(RoundedRectangle(cornerRadius: 12))
                        .overlay {
                            if isCurrent {
                                RoundedRectangle(cornerRadius: 12)
                                    .fill(.black.opacity(0.42))
                                Image(systemName: isPlaying ? "waveform" : "pause.fill")
                                    .font(.system(size: 16, weight: .bold))
                                    .foregroundStyle(.white)
                            }
                        }

                    VStack(alignment: .leading, spacing: 4) {
                        HStack(spacing: 6) {
                            Text(track.title)
                                .font(.system(size: 14, weight: .semibold))
                                .foregroundStyle(isCurrent ? Color(red: 0.78, green: 0.65, blue: 1.0) : Color.white)
                                .lineLimit(1)
                            if track.isFavorite {
                                Image(systemName: "heart.fill")
                                    .font(.system(size: 10))
                                    .foregroundStyle(.pink)
                            }
                        }
                        Text("\(track.artist) • \(novaFormatTime(track.duration))")
                            .font(.system(size: 12))
                            .foregroundStyle(.white.opacity(0.58))
                            .lineLimit(1)
                    }
                    Spacer()
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            Menu {
                Button(action: onTap) {
                    Label("Reproducir ahora", systemImage: "play.fill")
                }
                Button(action: onPlayNext) {
                    Label("Reproducir a continuación", systemImage: "text.insert")
                }
                Button(action: onEnqueue) {
                    Label("Añadir a la cola", systemImage: "text.append")
                }
                Button(action: onAddToPlaylist) {
                    Label("Añadir a playlist", systemImage: "music.note.list")
                }
                Button(action: onToggleFavorite) {
                    Label(track.isFavorite ? "Quitar de favoritas" : "Marcar favorita",
                          systemImage: track.isFavorite ? "heart.slash" : "heart")
                }
                Button(action: onEdit) {
                    Label("Editar información", systemImage: "pencil")
                }
                Divider()
                Button(role: .destructive, action: onDelete) {
                    Label("Eliminar canción", systemImage: "trash")
                }
            } label: {
                Image(systemName: "ellipsis")
                    .foregroundStyle(.white.opacity(0.6))
                    .frame(width: 34, height: 34)
                    .contentShape(Rectangle())
            }
        }
        .padding(10)
        .background(isCurrent ? Color.white.opacity(0.11) : Color.white.opacity(0.055),
                    in: RoundedRectangle(cornerRadius: 17))
        .overlay(
            RoundedRectangle(cornerRadius: 17)
                .stroke(isCurrent ? Color(red: 0.72, green: 0.56, blue: 1.0).opacity(0.45) : Color.clear, lineWidth: 1)
        )
        .contextMenu {
            Button(action: onTap) { Label("Reproducir ahora", systemImage: "play.fill") }
            Button(action: onPlayNext) { Label("Reproducir a continuación", systemImage: "text.insert") }
            Button(action: onEnqueue) { Label("Añadir a la cola", systemImage: "text.append") }
            Button(action: onAddToPlaylist) { Label("Añadir a playlist", systemImage: "music.note.list") }
            Button(action: onToggleFavorite) {
                Label(track.isFavorite ? "Quitar de favoritas" : "Marcar favorita",
                      systemImage: track.isFavorite ? "heart.slash" : "heart")
            }
            Button(action: onEdit) { Label("Editar información", systemImage: "pencil") }
            Button(role: .destructive, action: onDelete) { Label("Eliminar canción", systemImage: "trash") }
        }
    }

    @ViewBuilder private var trackArtwork: some View {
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
    let onImportFiles: () -> Void
    @State private var selectedPhotoVideos: [PhotosPickerItem] = []

    var body: some View {
        ScrollView(showsIndicators: false) {
            VStack(spacing: 18) {
                Spacer(minLength: 16)

                Image(systemName: "waveform.badge.plus")
                    .font(.system(size: 46, weight: .light))
                    .foregroundStyle(.white)
                    .symbolEffect(.pulse, options: .repeating)

                Text("Tu música vive aquí.")
                    .font(.system(size: 25, weight: .bold, design: .rounded))

                Text("Importa MP3, M4A, AAC, WAV o FLAC desde Archivos,\nextrae audio de videos en Fotos o usa «Abrir en Nova».")
                    .font(.system(size: 13.5))
                    .multilineTextAlignment(.center)
                    .foregroundStyle(.white.opacity(0.68))
                    .lineSpacing(4)

                Button(action: onImportFiles) {
                    Label(library.isImporting ? "Importando..." : "Seleccionar desde Archivos",
                          systemImage: "folder.badge.plus")
                        .font(.system(size: 15, weight: .bold))
                        .foregroundStyle(.white)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 17)
                        .background(LinearGradient(colors: [.purple, .blue], startPoint: .leading, endPoint: .trailing),
                                    in: Capsule())
                        .shadow(color: .purple.opacity(0.35), radius: 22, y: 9)
                }
                .disabled(library.isImporting)

                PhotosPicker(
                    selection: $selectedPhotoVideos,
                    maxSelectionCount: 10,
                    matching: .videos
                ) {
                    Label("Extraer audio de Video (Fotos)", systemImage: "film.stack")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(.white)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 15)
                        .background(.ultraThinMaterial, in: Capsule())
                        .overlay(Capsule().stroke(.white.opacity(0.2), lineWidth: 1))
                }
                .disabled(library.isImporting)
                .onChange(of: selectedPhotoVideos) { _, newItems in
                    guard !newItems.isEmpty else { return }
                    Task {
                        library.isImporting = true
                        var urls: [URL] = []
                        var titles: [URL: String] = [:]
                        for (index, item) in newItems.enumerated() {
                            if let picked = try? await item.loadTransferable(type: PickedVideoItem.self) {
                                urls.append(picked.url)
                                let rawName = picked.url.deletingPathExtension().lastPathComponent
                                if UUID(uuidString: rawName) != nil || rawName.isEmpty {
                                    titles[picked.url] = "Audio de video \(library.tracks.count + index + 1)"
                                }
                            }
                        }
                        selectedPhotoVideos = []
                        if !urls.isEmpty {
                            await library.importFiles(urls, customDefaultTitles: titles)
                        } else {
                            library.isImporting = false
                            library.notify("No se pudo cargar el video de Fotos.")
                        }
                    }
                }

                Button {
                    Task { await library.scanDocumentsDropFolder(silentIfEmpty: false) }
                } label: {
                    Label("Escanear carpeta Nova en Archivos", systemImage: "arrow.clockwise")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.85))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 13)
                        .background(.white.opacity(0.08), in: Capsule())
                        .overlay(Capsule().stroke(.white.opacity(0.14), lineWidth: 1))
                }
                .buttonStyle(.plain)
                .disabled(library.isImporting)

                if let status = library.lastImportStatus {
                    Text(status)
                        .font(.system(size: 12.5, weight: .medium))
                        .foregroundStyle(Color(red: 0.80, green: 0.72, blue: 1.0))
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 10)
                        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 14))
                }

                VStack(alignment: .leading, spacing: 6) {
                    Text("CONSEJO RÁPIDO")
                        .font(.system(size: 10, weight: .bold))
                        .tracking(1.6)
                        .foregroundStyle(.white.opacity(0.55))
                    Text("Si descargas música en Safari o Telegram, toca Compartir → «Abrir en Nova» o copia tus MP3 dentro de Archivos → En mi iPhone → Nova.")
                        .font(.system(size: 12))
                        .foregroundStyle(.white.opacity(0.65))
                        .lineSpacing(3)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(14)
                .background(.white.opacity(0.05), in: RoundedRectangle(cornerRadius: 16))
                .overlay(RoundedRectangle(cornerRadius: 16).stroke(.white.opacity(0.1), lineWidth: 1))

                Spacer(minLength: 10)
            }
            .padding(.horizontal, 26)
        }
    }
}

struct SettingsScreen: View {
    @EnvironmentObject private var player: MusicPlayer
    @EnvironmentObject private var library: MusicLibrary

    private let rates: [Float] = [0.75, 1.0, 1.25, 1.5, 2.0]
    private let timerMinutes = [15, 30, 45, 60]

    var body: some View {
        ScrollView(showsIndicators: false) {
            VStack(spacing: 14) {
                VStack(alignment: .leading, spacing: 10) {
                    HStack(spacing: 12) {
                        iconBadge("moon.zzz.fill")
                        VStack(alignment: .leading, spacing: 3) {
                            Text("Temporizador de apagado")
                                .font(.system(size: 14, weight: .semibold))
                            Text(sleepTimerLabel)
                                .font(.system(size: 11))
                                .foregroundStyle(.white.opacity(0.58))
                        }
                        Spacer()
                        if player.sleepTimerRemaining != nil {
                            Button("Cancelar") {
                                player.setSleepTimer(minutes: nil)
                            }
                            .font(.system(size: 11, weight: .bold))
                            .foregroundStyle(.pink)
                        }
                    }

                    HStack(spacing: 8) {
                        ForEach(timerMinutes, id: \.self) { mins in
                            Button {
                                player.setSleepTimer(minutes: mins)
                                UISelectionFeedbackGenerator().selectionChanged()
                            } label: {
                                Text("\(mins)m")
                                    .font(.system(size: 12, weight: .semibold))
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 8)
                                    .background(.white.opacity(0.08), in: Capsule())
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
                .novaCard()

                VStack(alignment: .leading, spacing: 10) {
                    HStack(spacing: 12) {
                        iconBadge("speedometer")
                        VStack(alignment: .leading, spacing: 3) {
                            Text("Velocidad de reproducción")
                                .font(.system(size: 14, weight: .semibold))
                            Text("Actual: \(String(format: "%.2gx", Double(player.playbackRate)))")
                                .font(.system(size: 11))
                                .foregroundStyle(.white.opacity(0.58))
                        }
                        Spacer()
                    }
                    HStack(spacing: 8) {
                        ForEach(rates, id: \.self) { rate in
                            let selected = abs(player.playbackRate - rate) < 0.01
                            Button {
                                player.setPlaybackRate(rate)
                                UISelectionFeedbackGenerator().selectionChanged()
                            } label: {
                                Text("\(String(format: "%.2gx", Double(rate)))")
                                    .font(.system(size: 12, weight: .semibold))
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 8)
                                    .background(selected ? Color(red: 0.48, green: 0.30, blue: 0.85).opacity(0.65) : Color.white.opacity(0.08), in: Capsule())
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
                .novaCard()

                HStack(spacing: 12) {
                    iconBadge("headphones")
                    VStack(alignment: .leading, spacing: 3) {
                        Text("Pausar al desconectar")
                            .font(.system(size: 14, weight: .semibold))
                        Text("Detiene el audio al quitar auriculares")
                            .font(.system(size: 11))
                            .foregroundStyle(.white.opacity(0.58))
                    }
                    Spacer()
                    Toggle("", isOn: $player.pauseOnRouteDisconnect)
                        .labelsHidden()
                        .tint(.purple)
                }
                .novaCard()

                VStack(alignment: .leading, spacing: 12) {
                    HStack(spacing: 12) {
                        iconBadge("internaldrive")
                        VStack(alignment: .leading, spacing: 3) {
                            Text("Almacenamiento local")
                                .font(.system(size: 14, weight: .semibold))
                            Text("\(library.tracks.count) pistas • \(library.playlists.count) playlists • \(library.totalStorageFormatted())")
                                .font(.system(size: 11))
                                .foregroundStyle(.white.opacity(0.58))
                        }
                        Spacer()
                    }
                    HStack(spacing: 10) {
                        Button {
                            Task { await library.scanDocumentsDropFolder(silentIfEmpty: false) }
                        } label: {
                            Text("Escanear carpeta")
                                .font(.system(size: 12, weight: .semibold))
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 10)
                                .background(.white.opacity(0.09), in: Capsule())
                        }
                        .buttonStyle(.plain)

                        Button {
                            library.clearArtworkMemoryAndOrphans()
                        } label: {
                            Text("Optimizar caché")
                                .font(.system(size: 12, weight: .semibold))
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 10)
                                .background(.white.opacity(0.09), in: Capsule())
                        }
                        .buttonStyle(.plain)
                    }
                }
                .novaCard()

                HStack(spacing: 12) {
                    iconBadge("sparkles")
                    VStack(alignment: .leading, spacing: 3) {
                        Text("NovaMusic Pro")
                            .font(.system(size: 14, weight: .semibold))
                        Text("Versión 1.2 • Audio local MP3, M4A, WAV, FLAC, AAC y video")
                            .font(.system(size: 11))
                            .foregroundStyle(.white.opacity(0.58))
                    }
                    Spacer()
                }
                .novaCard()
            }
            .padding(.horizontal, 22)
            .padding(.top, 14)
            .padding(.bottom, 20)
        }
    }

    private var sleepTimerLabel: String {
        guard let remaining = player.sleepTimerRemaining else { return "Desactivado" }
        return "Se detendrá en \(novaFormatTime(remaining))"
    }

    private func iconBadge(_ systemName: String) -> some View {
        Image(systemName: systemName)
            .font(.system(size: 17))
            .frame(width: 40, height: 40)
            .background(.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 12))
    }
}

private extension View {
    func novaCard() -> some View {
        self
            .padding(14)
            .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 18))
            .overlay(RoundedRectangle(cornerRadius: 18).stroke(.white.opacity(0.1), lineWidth: 1))
    }
}

struct NowPlayingScreen: View {
    @EnvironmentObject private var player: MusicPlayer
    @EnvironmentObject private var library: MusicLibrary
    @Environment(\.dismiss) private var dismiss

    @State private var activeModal: NowPlayingModal?

    var body: some View {
        ZStack {
            DynamicBackdrop(artwork: player.currentTrack?.artwork, trackID: player.currentTrack?.id)
                .ignoresSafeArea()

            VStack(spacing: 20) {
                Capsule().fill(.white.opacity(0.28)).frame(width: 38, height: 5).padding(.top, 12)

                HStack {
                    Button { dismiss() } label: {
                        Image(systemName: "chevron.down")
                            .font(.system(size: 18, weight: .semibold))
                            .frame(width: 36, height: 36)
                    }
                    Spacer()
                    Text("REPRODUCIENDO AHORA")
                        .font(.system(size: 10, weight: .bold))
                        .tracking(2)
                    Spacer()
                    if let track = player.currentTrack {
                        Menu {
                            Button { activeModal = .queue } label: {
                                Label("Ver cola de reproducción", systemImage: "list.bullet")
                            }
                            Button { activeModal = .pickPlaylist(track) } label: {
                                Label("Añadir a playlist", systemImage: "music.note.list")
                            }
                            Button { library.toggleFavorite(track) } label: {
                                Label(track.isFavorite ? "Quitar de favoritas" : "Marcar favorita",
                                      systemImage: track.isFavorite ? "heart.slash" : "heart")
                            }
                            Button { activeModal = .editTrack(track) } label: {
                                Label("Editar información", systemImage: "pencil")
                            }
                        } label: {
                            Image(systemName: "ellipsis")
                                .font(.system(size: 18, weight: .semibold))
                                .frame(width: 36, height: 36)
                        }
                    } else {
                        Color.clear.frame(width: 36, height: 36)
                    }
                }
                .foregroundStyle(.white.opacity(0.85))
                .padding(.horizontal, 22)

                Spacer(minLength: 0)

                if let track = player.currentTrack {
                    AlbumCoverCard(track: track, width: 280)
                        .scaleEffect(1.03)
                        .shadow(color: .black.opacity(0.35), radius: 35, y: 20)

                    HStack(alignment: .center) {
                        VStack(alignment: .leading, spacing: 5) {
                            Text(track.title)
                                .font(.system(size: 22, weight: .bold, design: .rounded))
                                .lineLimit(1)
                            Text("\(track.artist) • \(track.album)")
                                .font(.system(size: 14))
                                .foregroundStyle(.white.opacity(0.65))
                                .lineLimit(1)
                        }
                        Spacer()
                        Button {
                            library.toggleFavorite(track)
                            UIImpactFeedbackGenerator(style: .light).impactOccurred()
                        } label: {
                            Image(systemName: track.isFavorite ? "heart.fill" : "heart")
                                .font(.system(size: 23))
                                .foregroundStyle(track.isFavorite ? Color.pink : Color.white.opacity(0.85))
                                .symbolEffect(.bounce, value: track.isFavorite)
                                .frame(width: 40, height: 40)
                        }
                        .buttonStyle(.plain)
                    }
                    .padding(.horizontal, 28)

                    PlaybackControls()
                        .padding(.horizontal, 28)

                    HStack(spacing: 14) {
                        Button { activeModal = .queue } label: {
                            Label("Cola (\(player.queue.count))", systemImage: "list.bullet")
                                .font(.system(size: 12, weight: .semibold))
                                .padding(.horizontal, 14)
                                .padding(.vertical, 9)
                                .background(.ultraThinMaterial, in: Capsule())
                                .overlay(Capsule().stroke(.white.opacity(0.15), lineWidth: 1))
                        }
                        .buttonStyle(.plain)

                        Menu {
                            ForEach([Float(0.75), 1.0, 1.25, 1.5, 2.0], id: \.self) { rate in
                                Button("\(String(format: "%.2gx", Double(rate)))") {
                                    player.setPlaybackRate(rate)
                                }
                            }
                        } label: {
                            Label("\(String(format: "%.2gx", Double(player.playbackRate)))", systemImage: "speedometer")
                                .font(.system(size: 12, weight: .semibold))
                                .padding(.horizontal, 14)
                                .padding(.vertical, 9)
                                .background(.ultraThinMaterial, in: Capsule())
                                .overlay(Capsule().stroke(.white.opacity(0.15), lineWidth: 1))
                        }

                        Menu {
                            Button("15 minutos") { player.setSleepTimer(minutes: 15) }
                            Button("30 minutos") { player.setSleepTimer(minutes: 30) }
                            Button("45 minutos") { player.setSleepTimer(minutes: 45) }
                            Button("60 minutos") { player.setSleepTimer(minutes: 60) }
                            if player.sleepTimerRemaining != nil {
                                Divider()
                                Button("Desactivar", role: .destructive) { player.setSleepTimer(minutes: nil) }
                            }
                        } label: {
                            Label(
                                player.sleepTimerRemaining.map { novaFormatTime($0) } ?? "Timer",
                                systemImage: "moon.zzz"
                            )
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(player.sleepTimerRemaining != nil ? Color(red: 0.78, green: 0.65, blue: 1.0) : Color.white)
                            .padding(.horizontal, 14)
                            .padding(.vertical, 9)
                            .background(.ultraThinMaterial, in: Capsule())
                            .overlay(Capsule().stroke(.white.opacity(0.15), lineWidth: 1))
                        }
                    }
                    .foregroundStyle(.white)
                    .padding(.bottom, 12)
                } else {
                    Text("Selecciona una canción")
                        .foregroundStyle(.white.opacity(0.7))
                }

                Spacer(minLength: 0)
            }
        }
        .sheet(item: $activeModal) { modal in
            switch modal {
            case .queue:
                QueueSheet()
            case .pickPlaylist(let track):
                PlaylistPickerSheet(track: track)
            case .editTrack(let track):
                TrackMetadataSheet(track: track)
            }
        }
    }
}

struct QueueSheet: View {
    @EnvironmentObject private var player: MusicPlayer
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                ForEach(Array(player.queue.enumerated()), id: \.element.id) { index, item in
                    let isCurrent = (index == player.currentQueueIndex)
                    Button {
                        player.jumpToQueueIndex(index)
                    } label: {
                        HStack(spacing: 12) {
                            Group {
                                if let art = item.track.artwork {
                                    Image(uiImage: art).resizable().scaledToFill()
                                } else {
                                    RoundedRectangle(cornerRadius: 8).fill(.purple.gradient)
                                        .overlay(Image(systemName: "music.note").foregroundStyle(.white))
                                }
                            }
                            .frame(width: 44, height: 44)
                            .clipShape(RoundedRectangle(cornerRadius: 8))

                            VStack(alignment: .leading, spacing: 3) {
                                Text(item.track.title)
                                    .font(.system(size: 14, weight: isCurrent ? .bold : .medium))
                                    .foregroundStyle(isCurrent ? Color(red: 0.78, green: 0.65, blue: 1.0) : Color.white)
                                    .lineLimit(1)
                                Text(item.track.artist)
                                    .font(.system(size: 12))
                                    .foregroundStyle(.white.opacity(0.6))
                                    .lineLimit(1)
                            }
                            Spacer()
                            if isCurrent {
                                Image(systemName: "waveform")
                                    .foregroundStyle(Color(red: 0.78, green: 0.65, blue: 1.0))
                            }
                        }
                    }
                    .listRowBackground(Color.white.opacity(isCurrent ? 0.12 : 0.04))
                }
                .onDelete { offsets in
                    player.removeFromQueue(at: offsets)
                }
                .onMove { source, destination in
                    player.moveQueue(from: source, to: destination)
                }
            }
            .scrollContentBackground(.hidden)
            .background(Color(red: 0.04, green: 0.05, blue: 0.11).ignoresSafeArea())
            .navigationTitle("Cola (\(player.queue.count))")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Cerrar") { dismiss() }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    HStack {
                        if player.queue.count > 1 {
                            Button("Limpiar") { player.clearUpNext() }
                                .foregroundStyle(.pink)
                        }
                        EditButton()
                    }
                }
            }
        }
        .preferredColorScheme(.dark)
    }
}

struct TrackMetadataSheet: View {
    @EnvironmentObject private var library: MusicLibrary
    @Environment(\.dismiss) private var dismiss

    let track: Track
    @State private var title: String
    @State private var artist: String
    @State private var album: String

    init(track: Track) {
        self.track = track
        _title = State(initialValue: track.title)
        _artist = State(initialValue: track.artist)
        _album = State(initialValue: track.album)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Detalles de la pista") {
                    TextField("Título", text: $title)
                    TextField("Artista", text: $artist)
                    TextField("Álbum", text: $album)
                }
                Section("Archivo") {
                    LabeledContent("Duración", value: novaFormatTime(track.duration))
                    LabeledContent("Reproducciones", value: "\(track.playCount)")
                }
            }
            .navigationTitle("Editar información")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancelar") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Guardar") {
                        library.updateMetadata(for: track.id, title: title, artist: artist, album: album)
                        dismiss()
                    }
                    .fontWeight(.bold)
                }
            }
        }
        .preferredColorScheme(.dark)
    }
}

struct PlaylistPickerSheet: View {
    @EnvironmentObject private var library: MusicLibrary
    @Environment(\.dismiss) private var dismiss

    let track: Track
    @State private var newName = ""

    var body: some View {
        NavigationStack {
            List {
                Section("Crear playlist con esta canción") {
                    HStack {
                        TextField("Nombre de nueva playlist", text: $newName)
                        Button("Crear") {
                            library.createPlaylist(name: newName, initialTrack: track)
                            library.notify("Añadida a \(newName).")
                            dismiss()
                        }
                        .disabled(newName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    }
                }

                if !library.playlists.isEmpty {
                    Section("Tus playlists") {
                        ForEach(library.playlists) { playlist in
                            let alreadyIn = playlist.trackIDs.contains(track.id)
                            Button {
                                library.addTrack(track, to: playlist)
                                library.notify("Añadida a \(playlist.name).")
                                dismiss()
                            } label: {
                                HStack {
                                    Text(playlist.name)
                                        .foregroundStyle(.white)
                                    Spacer()
                                    if alreadyIn {
                                        Image(systemName: "checkmark.circle.fill")
                                            .foregroundStyle(.purple)
                                    }
                                }
                            }
                        }
                    }
                }
            }
            .navigationTitle("Añadir a playlist")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cerrar") { dismiss() }
                }
            }
        }
        .preferredColorScheme(.dark)
    }
}

struct PlaylistDetailSheet: View {
    @EnvironmentObject private var library: MusicLibrary
    @EnvironmentObject private var player: MusicPlayer
    @Environment(\.dismiss) private var dismiss

    let playlistID: UUID
    let onPlay: (Track, [Track]) -> Void
    @State private var showAddTracks = false

    private var playlist: Playlist? {
        library.playlists.first(where: { $0.id == playlistID })
    }

    private var playlistTracks: [Track] {
        guard let playlist else { return [] }
        return library.tracks(in: playlist)
    }

    var body: some View {
        NavigationStack {
            Group {
                if let playlist {
                    List {
                        if !playlistTracks.isEmpty {
                            Section {
                                HStack(spacing: 12) {
                                    Button {
                                        player.playAll(playlistTracks, shuffled: false)
                                        dismiss()
                                    } label: {
                                        Label("Reproducir", systemImage: "play.fill")
                                            .frame(maxWidth: .infinity)
                                    }
                                    .buttonStyle(.borderedProminent)
                                    .tint(.purple)

                                    Button {
                                        player.playAll(playlistTracks, shuffled: true)
                                        dismiss()
                                    } label: {
                                        Label("Aleatorio", systemImage: "shuffle")
                                            .frame(maxWidth: .infinity)
                                    }
                                    .buttonStyle(.bordered)
                                }
                            }
                            .listRowBackground(Color.clear)
                        }

                        Section("Canciones (\(playlistTracks.count))") {
                            if playlistTracks.isEmpty {
                                Text("Esta playlist aún está vacía. Toca + para añadir canciones.")
                                    .foregroundStyle(.white.opacity(0.6))
                            } else {
                                ForEach(playlistTracks) { track in
                                    Button {
                                        onPlay(track, playlistTracks)
                                        dismiss()
                                    } label: {
                                        HStack(spacing: 12) {
                                            Group {
                                                if let art = track.artwork {
                                                    Image(uiImage: art).resizable().scaledToFill()
                                                } else {
                                                    RoundedRectangle(cornerRadius: 8).fill(.purple.gradient)
                                                        .overlay(Image(systemName: "music.note").foregroundStyle(.white))
                                                }
                                            }
                                            .frame(width: 44, height: 44)
                                            .clipShape(RoundedRectangle(cornerRadius: 8))

                                            VStack(alignment: .leading, spacing: 3) {
                                                Text(track.title)
                                                    .font(.system(size: 14, weight: .semibold))
                                                    .foregroundStyle(.white)
                                                    .lineLimit(1)
                                                Text(track.artist)
                                                    .font(.system(size: 12))
                                                    .foregroundStyle(.white.opacity(0.6))
                                                    .lineLimit(1)
                                            }
                                            Spacer()
                                            Text(novaFormatTime(track.duration))
                                                .font(.system(size: 11))
                                                .foregroundStyle(.white.opacity(0.5))
                                        }
                                    }
                                    .swipeActions {
                                        Button(role: .destructive) {
                                            library.removeTrack(track.id, from: playlist)
                                        } label: {
                                            Label("Quitar", systemImage: "trash")
                                        }
                                    }
                                }
                            }
                        }
                    }
                    .navigationTitle(playlist.name)
                    .navigationBarTitleDisplayMode(.inline)
                    .toolbar {
                        ToolbarItem(placement: .topBarLeading) {
                            Button("Cerrar") { dismiss() }
                        }
                        ToolbarItem(placement: .topBarTrailing) {
                            Button {
                                showAddTracks = true
                            } label: {
                                Image(systemName: "plus")
                            }
                        }
                    }
                    .sheet(isPresented: $showAddTracks) {
                        AddTracksToPlaylistSheet(playlist: playlist)
                    }
                } else {
                    Text("Playlist no encontrada")
                }
            }
        }
        .preferredColorScheme(.dark)
    }
}

struct AddTracksToPlaylistSheet: View {
    @EnvironmentObject private var library: MusicLibrary
    @Environment(\.dismiss) private var dismiss

    let playlist: Playlist

    private var currentPlaylist: Playlist {
        library.playlists.first(where: { $0.id == playlist.id }) ?? playlist
    }

    var body: some View {
        NavigationStack {
            List(library.tracks) { track in
                let isIn = currentPlaylist.trackIDs.contains(track.id)
                Button {
                    if isIn {
                        library.removeTrack(track.id, from: currentPlaylist)
                    } else {
                        library.addTrack(track, to: currentPlaylist)
                    }
                } label: {
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(track.title)
                                .foregroundStyle(.white)
                                .lineLimit(1)
                            Text(track.artist)
                                .font(.caption)
                                .foregroundStyle(.white.opacity(0.6))
                                .lineLimit(1)
                        }
                        Spacer()
                        Image(systemName: isIn ? "checkmark.circle.fill" : "plus.circle")
                            .foregroundStyle(isIn ? Color.purple : Color.white.opacity(0.6))
                    }
                }
            }
            .navigationTitle("Añadir canciones")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Listo") { dismiss() }
                }
            }
        }
        .preferredColorScheme(.dark)
    }
}
