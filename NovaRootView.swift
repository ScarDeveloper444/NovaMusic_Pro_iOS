import SwiftUI
import UniformTypeIdentifiers

struct NovaRootView: View {
    @EnvironmentObject private var library: MusicLibrary
    @EnvironmentObject private var player: MusicPlayer
    @State private var selectedTab: NovaTab = .home
    @State private var showImporter = false
    @State private var showNowPlaying = false
    @State private var showQueue = false
    @State private var toast: String?
    @State private var toastTask: Task<Void, Never>?
    @Namespace private var tabNamespace

    var body: some View {
        ZStack {
            DynamicBackdrop(artwork: player.currentTrack?.artwork, trackID: player.currentTrack?.id)
                .ignoresSafeArea()

            VStack(spacing: 0) {
                topBar
                ZStack {
                    switch selectedTab {
                    case .home:
                        homeContent
                            .transition(.asymmetric(insertion: .opacity.combined(with: .scale(scale: 0.97)), removal: .opacity))
                    case .library:
                        LibraryScreen(onPlay: { track, context in
                            player.play(track, in: context)
                        })
                        .transition(.move(edge: .trailing).combined(with: .opacity))
                    case .downloads:
                        ImportScreen(onImport: { showImporter = true })
                            .transition(.move(edge: .bottom).combined(with: .opacity))
                    case .settings:
                        SettingsScreen()
                            .transition(.opacity.combined(with: .scale(scale: 0.98)))
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)

                if player.currentTrack != nil && selectedTab != .home {
                    MiniPlayer { showNowPlaying = true }
                        .padding(.horizontal, 18)
                        .padding(.bottom, 8)
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                }
                bottomBar
            }
            .padding(.top, 8)

            if let toast {
                VStack {
                    Spacer()
                    Text(toast)
                        .font(.system(size: 13, weight: .semibold))
                        .padding(.horizontal, 18).padding(.vertical, 12)
                        .background(.ultraThinMaterial, in: Capsule())
                        .overlay(Capsule().stroke(.white.opacity(0.16), lineWidth: 1))
                        .padding(.bottom, 100)
                }
                .transition(.move(edge: .bottom).combined(with: .opacity))
                .zIndex(10)
            }
        }
        .animation(.spring(response: 0.55, dampingFraction: 0.86), value: selectedTab)
        .animation(.spring(response: 0.55, dampingFraction: 0.82), value: player.currentTrack?.id)
        .fileImporter(
            isPresented: $showImporter,
            allowedContentTypes: [.audio],
            allowsMultipleSelection: true
        ) { result in
            switch result {
            case .success(let urls):
                Task {
                    await library.importFiles(urls)
                }
            case .failure:
                showToast("No se pudieron abrir los archivos.")
            }
        }
        .sheet(isPresented: $showNowPlaying) {
            NowPlayingScreen()
                .presentationDetents([.large])
                .presentationDragIndicator(.hidden)
        }
        .sheet(isPresented: $showQueue) {
            QueueSheet()
        }
        .onChange(of: library.importMessage) { _, value in
            if let value {
                showToast(value)
                library.importMessage = nil
            }
        }
        .onChange(of: library.tracks) { _, updated in
            player.syncLibraryUpdate(updated)
        }
        .onReceive(NotificationCenter.default.publisher(for: .novaTrackStarted)) { notification in
            if let trackID = notification.object as? UUID {
                library.incrementPlayCount(for: trackID)
            }
        }
    }

    private func showToast(_ message: String) {
        toastTask?.cancel()
        withAnimation(.spring()) { toast = message }
        toastTask = Task {
            try? await Task.sleep(for: .seconds(2.5))
            if !Task.isCancelled {
                withAnimation(.easeOut) { toast = nil }
            }
        }
    }

    private var topBar: some View {
        HStack(alignment: .center) {
            VStack(alignment: .leading, spacing: 2) {
                Text("N O V A")
                    .font(.system(size: 11, weight: .bold, design: .rounded))
                    .tracking(3.8)
                    .foregroundStyle(.white.opacity(0.65))
                Text(selectedTab.title)
                    .font(.system(size: 29, weight: .bold, design: .rounded))
                    .contentTransition(.opacity)
            }
            Spacer()
            HStack(spacing: 10) {
                if player.currentTrack != nil {
                    Button {
                        showQueue = true
                        UIImpactFeedbackGenerator(style: .light).impactOccurred()
                    } label: {
                        Image(systemName: "list.bullet")
                            .font(.system(size: 17, weight: .medium))
                            .foregroundStyle(.white)
                            .frame(width: 42, height: 42)
                            .background(.ultraThinMaterial, in: Circle())
                            .overlay(Circle().stroke(.white.opacity(0.18), lineWidth: 1))
                    }
                    .accessibilityLabel("Cola de reproducción")
                }

                Button {
                    showImporter = true
                    UIImpactFeedbackGenerator(style: .light).impactOccurred()
                } label: {
                    Image(systemName: "plus")
                        .font(.system(size: 18, weight: .medium))
                        .foregroundStyle(.white)
                        .frame(width: 46, height: 46)
                        .background(.ultraThinMaterial, in: Circle())
                        .overlay(Circle().stroke(.white.opacity(0.18), lineWidth: 1))
                        .shadow(color: .black.opacity(0.16), radius: 16, y: 8)
                }
                .accessibilityLabel("Añadir música")
            }
        }
        .padding(.horizontal, 24)
        .padding(.bottom, 8)
    }

    private var homeContent: some View {
        GeometryReader { proxy in
            VStack(spacing: 0) {
                Spacer(minLength: 4)
                AlbumCarousel(tracks: library.tracks, onSelect: { track in
                    player.play(track, in: library.tracks)
                })
                .frame(height: min(proxy.size.height * 0.46, 360))
                Spacer(minLength: 10)

                if let track = player.currentTrack {
                    HStack(alignment: .center) {
                        VStack(alignment: .leading, spacing: 5) {
                            Text(track.title)
                                .font(.system(size: 23, weight: .bold, design: .rounded))
                                .lineLimit(1)
                                .contentTransition(.numericText())
                            Text(track.artist)
                                .font(.system(size: 15, weight: .medium))
                                .foregroundStyle(.white.opacity(0.65))
                                .lineLimit(1)
                        }
                        Spacer()
                        Button {
                            library.toggleFavorite(track)
                            UIImpactFeedbackGenerator(style: .light).impactOccurred()
                        } label: {
                            Image(systemName: track.isFavorite ? "heart.fill" : "heart")
                                .font(.system(size: 23, weight: .light))
                                .foregroundStyle(track.isFavorite ? Color.pink : Color.white.opacity(0.85))
                                .symbolEffect(.bounce, value: track.isFavorite)
                                .frame(width: 40, height: 40)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(track.isFavorite ? "Quitar de favoritas" : "Marcar favorita")
                    }
                    .padding(.horizontal, 28)
                    .transition(.opacity.combined(with: .offset(y: 10)))
                } else {
                    VStack(spacing: 6) {
                        Text("Tu música. Sin límites.")
                            .font(.system(size: 22, weight: .bold, design: .rounded))
                        Text(library.tracks.isEmpty
                             ? "Importa tus canciones y crea tu propia biblioteca."
                             : "Toca una portada o reproduce tu biblioteca.")
                            .font(.system(size: 13))
                            .foregroundStyle(.white.opacity(0.65))
                    }
                }

                if player.currentTrack != nil {
                    PlaybackControls()
                        .padding(.horizontal, 25)
                        .padding(.top, 22)
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                } else if !library.tracks.isEmpty {
                    HStack(spacing: 12) {
                        Button {
                            player.playAll(library.tracks, shuffled: false)
                        } label: {
                            Label("Reproducir", systemImage: "play.fill")
                                .font(.system(size: 15, weight: .semibold))
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 17)
                                .background(.ultraThinMaterial, in: Capsule())
                                .overlay(Capsule().stroke(.white.opacity(0.22), lineWidth: 1))
                        }
                        Button {
                            player.playAll(library.tracks, shuffled: true)
                        } label: {
                            Label("Aleatorio", systemImage: "shuffle")
                                .font(.system(size: 15, weight: .semibold))
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 17)
                                .background(Color(red: 0.48, green: 0.30, blue: 0.85).opacity(0.55), in: Capsule())
                                .overlay(Capsule().stroke(.white.opacity(0.22), lineWidth: 1))
                        }
                    }
                    .foregroundStyle(.white)
                    .padding(.horizontal, 24)
                    .padding(.top, 22)
                } else {
                    Button { showImporter = true } label: {
                        Label("Importar música", systemImage: "music.note")
                            .font(.system(size: 15, weight: .semibold))
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 18)
                            .background(.ultraThinMaterial, in: Capsule())
                            .overlay(Capsule().stroke(.white.opacity(0.2), lineWidth: 1))
                    }
                    .padding(.horizontal, 24)
                    .padding(.top, 24)
                }
                Spacer(minLength: 16)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private var bottomBar: some View {
        HStack(spacing: 0) {
            ForEach(NovaTab.allCases) { tab in
                Button {
                    withAnimation(.spring(response: 0.48, dampingFraction: 0.82)) {
                        selectedTab = tab
                    }
                    UISelectionFeedbackGenerator().selectionChanged()
                } label: {
                    VStack(spacing: 6) {
                        Image(systemName: selectedTab == tab ? tab.selectedIcon : tab.icon)
                            .font(.system(size: 19, weight: .semibold))
                            .symbolEffect(.bounce, value: selectedTab == tab)
                        Text(tab.label)
                            .font(.system(size: 10, weight: selectedTab == tab ? .bold : .medium))
                    }
                    .foregroundStyle(selectedTab == tab ? Color.white : Color.white.opacity(0.48))
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 13)
                    .background {
                        if selectedTab == tab {
                            Capsule()
                                .fill(Color.white.opacity(0.10))
                                .matchedGeometryEffect(id: "tab-pill", in: tabNamespace)
                                .padding(.horizontal, 8)
                        }
                    }
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 8)
        .background(.ultraThinMaterial, in: Capsule())
        .overlay(Capsule().stroke(.white.opacity(0.13), lineWidth: 1))
        .padding(.horizontal, 18)
        .padding(.bottom, 8)
    }
}

enum NovaTab: String, CaseIterable, Identifiable {
    case home, library, downloads, settings
    var id: String { rawValue }
    var title: String {
        switch self {
        case .home: "Inicio"
        case .library: "Biblioteca"
        case .downloads: "Importar música"
        case .settings: "Ajustes"
        }
    }
    var label: String {
        switch self {
        case .home: "Inicio"
        case .library: "Biblioteca"
        case .downloads: "Importar"
        case .settings: "Ajustes"
        }
    }
    var icon: String {
        switch self {
        case .home: "house"
        case .library: "square.stack"
        case .downloads: "arrow.down.to.line"
        case .settings: "gearshape"
        }
    }
    var selectedIcon: String {
        switch self {
        case .home: "house.fill"
        case .library: "square.stack.fill"
        case .downloads: "arrow.down.to.line"
        case .settings: "gearshape.fill"
        }
    }
}
