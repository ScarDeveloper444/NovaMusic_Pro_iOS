import Foundation
import AVFoundation
import UIKit
import UniformTypeIdentifiers
import CryptoKit

extension Notification.Name {
    static let novaTrackRemoved = Notification.Name("novaTrackRemoved")
    static let novaTrackStarted = Notification.Name("novaTrackStarted")
}

struct ToastEvent: Equatable {
    let id = UUID()
    let message: String
}

final class ArtworkCache: @unchecked Sendable {
    static let shared = ArtworkCache()
    private let cache = NSCache<NSString, UIImage>()

    private init() {
        cache.countLimit = 150
    }

    func image(for filename: String?, legacyData: Data?) -> UIImage? {
        if let filename {
            let key = filename as NSString
            if let cached = cache.object(forKey: key) {
                return cached
            }
            let url = MusicLibrary.artworkFolder.appendingPathComponent(filename)
            if let data = try? Data(contentsOf: url), let image = UIImage(data: data) {
                cache.setObject(image, forKey: key)
                return image
            }
        }
        if let legacyData {
            return UIImage(data: legacyData)
        }
        return nil
    }

    func store(_ image: UIImage, for filename: String) {
        cache.setObject(image, forKey: filename as NSString)
    }

    func remove(for filename: String) {
        cache.removeObject(forKey: filename as NSString)
    }

    func clear() {
        cache.removeAllObjects()
    }
}

struct Track: Identifiable, Codable, Equatable, Hashable {
    let id: UUID
    let filename: String
    var title: String
    var artist: String
    var album: String
    var duration: Double
    var artworkFilename: String?
    var artworkData: Data?
    var isFavorite: Bool
    var dateAdded: Date
    var playCount: Int
    var contentHash: String?

    nonisolated var url: URL {
        MusicLibrary.musicFolder.appendingPathComponent(filename)
    }

    nonisolated var artworkURL: URL? {
        artworkFilename.map { MusicLibrary.artworkFolder.appendingPathComponent($0) }
    }

    nonisolated var artwork: UIImage? {
        ArtworkCache.shared.image(for: artworkFilename, legacyData: artworkData)
    }

    init(
        id: UUID = UUID(),
        filename: String,
        title: String,
        artist: String,
        album: String,
        duration: Double,
        artworkFilename: String? = nil,
        artworkData: Data? = nil,
        isFavorite: Bool = false,
        dateAdded: Date = Date(),
        playCount: Int = 0,
        contentHash: String? = nil
    ) {
        self.id = id
        self.filename = filename
        self.title = title
        self.artist = artist
        self.album = album
        self.duration = duration
        self.artworkFilename = artworkFilename
        self.artworkData = artworkData
        self.isFavorite = isFavorite
        self.dateAdded = dateAdded
        self.playCount = playCount
        self.contentHash = contentHash
    }

    enum CodingKeys: String, CodingKey {
        case id, filename, title, artist, album, duration
        case artworkFilename, artworkData, isFavorite, dateAdded, playCount, contentHash
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(UUID.self, forKey: .id)
        filename = try container.decode(String.self, forKey: .filename)
        title = try container.decode(String.self, forKey: .title)
        artist = try container.decode(String.self, forKey: .artist)
        album = try container.decode(String.self, forKey: .album)
        duration = try container.decode(Double.self, forKey: .duration)
        artworkFilename = try container.decodeIfPresent(String.self, forKey: .artworkFilename)
        artworkData = try container.decodeIfPresent(Data.self, forKey: .artworkData)
        isFavorite = try container.decodeIfPresent(Bool.self, forKey: .isFavorite) ?? false
        dateAdded = try container.decodeIfPresent(Date.self, forKey: .dateAdded) ?? Date()
        playCount = try container.decodeIfPresent(Int.self, forKey: .playCount) ?? 0
        contentHash = try container.decodeIfPresent(String.self, forKey: .contentHash)
    }
}

struct Playlist: Identifiable, Codable, Equatable {
    let id: UUID
    var name: String
    var trackIDs: [UUID]
    var createdAt: Date

    init(id: UUID = UUID(), name: String, trackIDs: [UUID] = [], createdAt: Date = Date()) {
        self.id = id
        self.name = name
        self.trackIDs = trackIDs
        self.createdAt = createdAt
    }
}

enum LibrarySortOrder: String, CaseIterable, Identifiable {
    case recent = "Recientes"
    case title = "Título"
    case artist = "Artista"
    var id: String { rawValue }
}

@MainActor
final class MusicLibrary: ObservableObject {
    @Published private(set) var tracks: [Track] = []
    @Published private(set) var playlists: [Playlist] = []
    @Published var toastEvent: ToastEvent?
    @Published var isImporting = false
    @Published var lastImportStatus: String?

    nonisolated static let audioExtensions: Set<String> = [
        "mp3", "m4a", "aac", "wav", "flac", "alac", "aiff", "aif", "caf"
    ]

    nonisolated static let videoExtensions: Set<String> = [
        "mp4", "mov", "m4v"
    ]

    nonisolated static var supportedExtensions: Set<String> {
        audioExtensions.union(videoExtensions)
    }

    nonisolated static var documentsFolder: URL {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
    }

    nonisolated static var musicFolder: URL {
        let folder = documentsFolder.appendingPathComponent("NovaAudio", isDirectory: true)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder
    }

    nonisolated static var artworkFolder: URL {
        let folder = documentsFolder.appendingPathComponent("NovaArtwork", isDirectory: true)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder
    }

    private var indexURL: URL {
        Self.documentsFolder.appendingPathComponent("nova-library.json")
    }

    private var playlistsURL: URL {
        Self.documentsFolder.appendingPathComponent("nova-playlists.json")
    }

    init() {
        loadIndex()
        loadPlaylists()
        migrateLegacyArtworkIfNeeded()
    }

    func notify(_ message: String) {
        lastImportStatus = message
        toastEvent = ToastEvent(message: message)
    }

    func importFiles(_ urls: [URL], customDefaultTitles: [URL: String] = [:]) async {
        guard !urls.isEmpty else { return }
        isImporting = true
        defer { isImporting = false }

        var imported = 0
        var duplicates = 0
        var skipped = 0
        var lastError: String?
        var existingHashes = Set(tracks.compactMap(\.contentHash))

        for source in urls {
            let hasAccess = source.startAccessingSecurityScopedResource()
            defer { if hasAccess { source.stopAccessingSecurityScopedResource() } }

            let rawExt = source.pathExtension.lowercased()
            let tempExt = rawExt.isEmpty ? "tmp" : rawExt
            let tempURL = FileManager.default.temporaryDirectory
                .appendingPathComponent("\(UUID().uuidString).\(tempExt)")

            do {
                try Self.copyWithCoordination(from: source, to: tempURL)

                let hash = Self.sha256Hex(of: tempURL)
                if let hash, existingHashes.contains(hash) {
                    try? FileManager.default.removeItem(at: tempURL)
                    duplicates += 1
                    continue
                }

                let tempAsset = AVURLAsset(url: tempURL)
                let audioTracks = (try? await tempAsset.loadTracks(withMediaType: .audio)) ?? []
                let videoTracks = (try? await tempAsset.loadTracks(withMediaType: .video)) ?? []

                guard !audioTracks.isEmpty || Self.audioExtensions.contains(rawExt) else {
                    try? FileManager.default.removeItem(at: tempURL)
                    skipped += 1
                    continue
                }

                let isVideoContainer = Self.videoExtensions.contains(rawExt) || !videoTracks.isEmpty
                let finalExt: String
                let destination: URL

                if isVideoContainer {
                    finalExt = "m4a"
                    destination = Self.musicFolder.appendingPathComponent("\(UUID().uuidString).m4a")
                    let exported = await Self.extractAudioToM4A(from: tempAsset, to: destination)
                    if !exported {
                        // Fallback: try keeping original container if it's mp4/m4v playable directly
                        let fallbackExt = rawExt.isEmpty ? "mp4" : rawExt
                        let fallbackDest = Self.musicFolder.appendingPathComponent("\(UUID().uuidString).\(fallbackExt)")
                        try FileManager.default.moveItem(at: tempURL, to: fallbackDest)
                        if let track = await buildTrack(
                            at: fallbackDest,
                            sourceURL: source,
                            defaultTitle: customDefaultTitles[source],
                            contentHash: hash,
                            videoAssetForThumbnail: nil
                        ) {
                            tracks.insert(track, at: 0)
                            if let hash { existingHashes.insert(hash) }
                            imported += 1
                        }
                        continue
                    } else {
                        let track = await buildTrack(
                            at: destination,
                            sourceURL: source,
                            defaultTitle: customDefaultTitles[source],
                            contentHash: hash,
                            videoAssetForThumbnail: tempAsset
                        )
                        try? FileManager.default.removeItem(at: tempURL)
                        if let track {
                            tracks.insert(track, at: 0)
                            if let hash { existingHashes.insert(hash) }
                            imported += 1
                        }
                    }
                } else {
                    finalExt = Self.audioExtensions.contains(rawExt) ? rawExt : "m4a"
                    let filename = "\(UUID().uuidString).\(finalExt)"
                    destination = Self.musicFolder.appendingPathComponent(filename)
                    try FileManager.default.moveItem(at: tempURL, to: destination)

                    if let track = await buildTrack(
                        at: destination,
                        sourceURL: source,
                        defaultTitle: customDefaultTitles[source],
                        contentHash: hash,
                        videoAssetForThumbnail: nil
                    ) {
                        tracks.insert(track, at: 0)
                        if let hash { existingHashes.insert(hash) }
                        imported += 1
                    }
                }

                // Clean up iOS Inbox or temporary picker copies
                let tmpPath = FileManager.default.temporaryDirectory.path
                if source.path.contains("/Documents/Inbox/") || source.path.hasPrefix(tmpPath) {
                    try? FileManager.default.removeItem(at: source)
                }
            } catch {
                try? FileManager.default.removeItem(at: tempURL)
                lastError = error.localizedDescription
                skipped += 1
            }
        }

        if imported > 0 {
            saveIndex()
        }

        if imported > 0 && duplicates > 0 {
            notify("\(imported) añadidas (\(duplicates) duplicadas omitidas).")
        } else if imported > 0 {
            notify(imported == 1 ? "1 canción añadida a Nova." : "\(imported) canciones añadidas a Nova.")
        } else if duplicates > 0 {
            notify(duplicates == 1 ? "Esta canción ya está en tu biblioteca." : "Esas canciones ya están en tu biblioteca.")
        } else if let lastError {
            notify("No se pudo importar: \(lastError)")
        } else if skipped > 0 {
            notify("El archivo seleccionado no contiene audio compatible.")
        }
    }

    private func buildTrack(
        at destination: URL,
        sourceURL: URL,
        defaultTitle: String?,
        contentHash: String?,
        videoAssetForThumbnail: AVURLAsset?
    ) async -> Track? {
        let asset = AVURLAsset(url: destination)
        let durationValue = try? await asset.load(.duration)
        let seconds = durationValue?.seconds ?? 0
        let metadata = (try? await asset.load(.commonMetadata)) ?? []

        func metadataString(_ identifier: AVMetadataIdentifier) async -> String? {
            guard let item = AVMetadataItem.metadataItems(
                from: metadata, filteredByIdentifier: identifier
            ).first else { return nil }
            let value = try? await item.load(.stringValue)
            let trimmed = value?.trimmingCharacters(in: .whitespacesAndNewlines)
            return (trimmed?.isEmpty == false) ? trimmed : nil
        }

        let fallbackName = defaultTitle ?? sourceURL.deletingPathExtension().lastPathComponent
        let title = await metadataString(.commonIdentifierTitle)
            ?? (fallbackName.isEmpty ? "Pista de audio" : fallbackName)
        let artist = await metadataString(.commonIdentifierArtist) ?? "Artista desconocido"
        let album = await metadataString(.commonIdentifierAlbumName) ?? "Álbum desconocido"

        var artworkFilename: String?
        if let item = AVMetadataItem.metadataItems(
            from: metadata, filteredByIdentifier: .commonIdentifierArtwork
        ).first, let rawData = try? await item.load(.dataValue) {
            artworkFilename = Self.saveOptimizedArtwork(from: rawData)
        } else if let videoAssetForThumbnail {
            artworkFilename = await Self.generateVideoThumbnail(from: videoAssetForThumbnail)
        }

        return Track(
            id: UUID(),
            filename: destination.lastPathComponent,
            title: title,
            artist: artist,
            album: album,
            duration: seconds.isFinite ? seconds : 0,
            artworkFilename: artworkFilename,
            artworkData: nil,
            isFavorite: false,
            dateAdded: Date(),
            playCount: 0,
            contentHash: contentHash
        )
    }

    func scanDocumentsDropFolder(silentIfEmpty: Bool = true) async {
        let fm = FileManager.default
        guard let items = try? fm.contentsOfDirectory(at: Self.documentsFolder, includingPropertiesForKeys: nil) else {
            return
        }
        let audioFiles = items.filter {
            !$0.hasDirectoryPath && Self.supportedExtensions.contains($0.pathExtension.lowercased())
        }
        guard !audioFiles.isEmpty else {
            if !silentIfEmpty {
                notify("No hay archivos nuevos en la carpeta Nova de Archivos.")
            }
            return
        }

        await importFiles(audioFiles)
        for file in audioFiles {
            try? fm.removeItem(at: file)
        }
    }

    func toggleFavorite(_ track: Track) {
        guard let index = tracks.firstIndex(where: { $0.id == track.id }) else { return }
        tracks[index].isFavorite.toggle()
        saveIndex()
    }

    func updateMetadata(for trackID: UUID, title: String, artist: String, album: String) {
        guard let index = tracks.firstIndex(where: { $0.id == trackID }) else { return }
        let cleanTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanArtist = artist.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanAlbum = album.trimmingCharacters(in: .whitespacesAndNewlines)

        tracks[index].title = cleanTitle.isEmpty ? tracks[index].title : cleanTitle
        tracks[index].artist = cleanArtist.isEmpty ? "Artista desconocido" : cleanArtist
        tracks[index].album = cleanAlbum.isEmpty ? "Álbum desconocido" : cleanAlbum
        saveIndex()
    }

    func incrementPlayCount(for trackID: UUID) {
        guard let index = tracks.firstIndex(where: { $0.id == trackID }) else { return }
        tracks[index].playCount += 1
        saveIndex()
    }

    func remove(_ track: Track) {
        try? FileManager.default.removeItem(at: track.url)
        if let artworkFilename = track.artworkFilename {
            try? FileManager.default.removeItem(at: Self.artworkFolder.appendingPathComponent(artworkFilename))
            ArtworkCache.shared.remove(for: artworkFilename)
        }
        tracks.removeAll { $0.id == track.id }
        for index in playlists.indices {
            playlists[index].trackIDs.removeAll { $0 == track.id }
        }
        saveIndex()
        savePlaylists()
        NotificationCenter.default.post(name: .novaTrackRemoved, object: track.id)
    }

    // MARK: - Playlists

    func createPlaylist(name: String, initialTrack: Track? = nil) {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        let ids = initialTrack.map { [$0.id] } ?? []
        let playlist = Playlist(name: trimmed, trackIDs: ids)
        playlists.insert(playlist, at: 0)
        savePlaylists()
    }

    func renamePlaylist(_ playlist: Playlist, to name: String) {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, let idx = playlists.firstIndex(where: { $0.id == playlist.id }) else { return }
        playlists[idx].name = trimmed
        savePlaylists()
    }

    func deletePlaylist(_ playlist: Playlist) {
        playlists.removeAll { $0.id == playlist.id }
        savePlaylists()
    }

    func addTrack(_ track: Track, to playlist: Playlist) {
        guard let idx = playlists.firstIndex(where: { $0.id == playlist.id }) else { return }
        if !playlists[idx].trackIDs.contains(track.id) {
            playlists[idx].trackIDs.append(track.id)
            savePlaylists()
        }
    }

    func removeTrack(_ trackID: UUID, from playlist: Playlist) {
        guard let idx = playlists.firstIndex(where: { $0.id == playlist.id }) else { return }
        playlists[idx].trackIDs.removeAll { $0 == trackID }
        savePlaylists()
    }

    func tracks(in playlist: Playlist) -> [Track] {
        let map = Dictionary(uniqueKeysWithValues: tracks.map { ($0.id, $0) })
        return playlist.trackIDs.compactMap { map[$0] }
    }

    func sortedTracks(filterFavorites: Bool, sortOrder: LibrarySortOrder, query: String) -> [Track] {
        var result = filterFavorites ? tracks.filter(\.isFavorite) : tracks
        if !query.isEmpty {
            result = result.filter {
                $0.title.localizedCaseInsensitiveContains(query) ||
                $0.artist.localizedCaseInsensitiveContains(query) ||
                $0.album.localizedCaseInsensitiveContains(query)
            }
        }
        switch sortOrder {
        case .recent:
            return result.sorted { $0.dateAdded > $1.dateAdded }
        case .title:
            return result.sorted { $0.title.localizedCaseInsensitiveCompare($1.title) == .orderedAscending }
        case .artist:
            return result.sorted { $0.artist.localizedCaseInsensitiveCompare($1.artist) == .orderedAscending }
        }
    }

    // MARK: - Storage & Cache

    func totalStorageFormatted() -> String {
        let audioSize = folderSize(Self.musicFolder)
        let artSize = folderSize(Self.artworkFolder)
        let total = audioSize + artSize
        return ByteCountFormatter.string(fromByteCount: total, countStyle: .file)
    }

    func clearArtworkMemoryAndOrphans() {
        ArtworkCache.shared.clear()
        let fm = FileManager.default
        let validAudio = Set(tracks.map(\.filename))
        let validArt = Set(tracks.compactMap(\.artworkFilename))

        if let audioFiles = try? fm.contentsOfDirectory(at: Self.musicFolder, includingPropertiesForKeys: nil) {
            for url in audioFiles where !validAudio.contains(url.lastPathComponent) {
                try? fm.removeItem(at: url)
            }
        }
        if let artFiles = try? fm.contentsOfDirectory(at: Self.artworkFolder, includingPropertiesForKeys: nil) {
            for url in artFiles where !validArt.contains(url.lastPathComponent) {
                try? fm.removeItem(at: url)
            }
        }
        notify("Caché optimizada correctamente.")
    }

    private func folderSize(_ url: URL) -> Int64 {
        let fm = FileManager.default
        guard let files = try? fm.contentsOfDirectory(at: url, includingPropertiesForKeys: [.fileSizeKey]) else {
            return 0
        }
        return files.reduce(0) { sum, file in
            let size = (try? file.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
            return sum + Int64(size)
        }
    }

    // MARK: - Helpers & Persistence

    nonisolated private static func copyWithCoordination(from source: URL, to destination: URL) throws {
        if FileManager.default.fileExists(atPath: destination.path) {
            try FileManager.default.removeItem(at: destination)
        }
        var coordError: NSError?
        var copyError: Error?
        let coordinator = NSFileCoordinator()
        coordinator.coordinate(readingItemAt: source, options: .withoutChanges, error: &coordError) { readableURL in
            do {
                try FileManager.default.copyItem(at: readableURL, to: destination)
            } catch {
                copyError = error
            }
        }
        if let coordError { throw coordError }
        if let copyError { throw copyError }
    }

    private static func extractAudioToM4A(from asset: AVURLAsset, to destination: URL) async -> Bool {
        if FileManager.default.fileExists(atPath: destination.path) {
            try? FileManager.default.removeItem(at: destination)
        }
        guard let exporter = AVAssetExportSession(asset: asset, presetName: AVAssetExportPresetAppleM4A) else {
            return false
        }
        exporter.outputURL = destination
        exporter.outputFileType = .m4a
        await exporter.export()
        return exporter.status == .completed
    }

    private static func generateVideoThumbnail(from asset: AVURLAsset) async -> String? {
        let generator = AVAssetImageGenerator(asset: asset)
        generator.appliesPreferredTrackTransform = true
        let targetTime = CMTime(seconds: 1, preferredTimescale: 600)
        if let cgImage = try? await generator.image(at: targetTime).image {
            let uiImage = UIImage(cgImage: cgImage)
            if let jpegData = uiImage.jpegData(compressionQuality: 0.85) {
                return saveOptimizedArtwork(from: jpegData)
            }
        }
        return nil
    }

    nonisolated private static func saveOptimizedArtwork(from data: Data) -> String? {
        guard let image = UIImage(data: data) else { return nil }
        let maxDimension: CGFloat = 900
        let size = image.size
        guard size.width > 0, size.height > 0 else { return nil }
        let scale = min(1.0, maxDimension / max(size.width, size.height))
        let targetSize = CGSize(width: size.width * scale, height: size.height * scale)

        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let renderer = UIGraphicsImageRenderer(size: targetSize, format: format)
        let resized = renderer.image { _ in
            image.draw(in: CGRect(origin: .zero, size: targetSize))
        }

        guard let jpegData = resized.jpegData(compressionQuality: 0.84) else { return nil }
        let filename = "\(UUID().uuidString).jpg"
        let destination = artworkFolder.appendingPathComponent(filename)
        do {
            try jpegData.write(to: destination, options: .atomic)
            ArtworkCache.shared.store(resized, for: filename)
            return filename
        } catch {
            return nil
        }
    }

    nonisolated private static func sha256Hex(of url: URL) -> String? {
        guard let handle = try? FileHandle(forReadingFrom: url) else { return nil }
        defer { try? handle.close() }
        var hasher = SHA256()
        while autoreleasepool(invoking: {
            let chunk = try? handle.read(upToCount: 262_144)
            guard let chunk, !chunk.isEmpty else { return false }
            hasher.update(data: chunk)
            return true
        }) {}
        return hasher.finalize().map { String(format: "%02x", $0) }.joined()
    }

    private func migrateLegacyArtworkIfNeeded() {
        var changed = false
        for index in tracks.indices {
            if let legacy = tracks[index].artworkData, tracks[index].artworkFilename == nil {
                if let artName = Self.saveOptimizedArtwork(from: legacy) {
                    tracks[index].artworkFilename = artName
                    tracks[index].artworkData = nil
                    changed = true
                }
            }
            if tracks[index].contentHash == nil,
               FileManager.default.fileExists(atPath: tracks[index].url.path),
               let hash = Self.sha256Hex(of: tracks[index].url) {
                tracks[index].contentHash = hash
                changed = true
            }
        }
        if changed { saveIndex() }
    }

    private func loadIndex() {
        guard let data = try? Data(contentsOf: indexURL),
              let saved = try? JSONDecoder().decode([Track].self, from: data) else { return }
        tracks = saved.filter { FileManager.default.fileExists(atPath: $0.url.path) }
    }

    private func saveIndex() {
        guard let data = try? JSONEncoder().encode(tracks) else { return }
        try? data.write(to: indexURL, options: .atomic)
    }

    private func loadPlaylists() {
        guard let data = try? Data(contentsOf: playlistsURL),
              let saved = try? JSONDecoder().decode([Playlist].self, from: data) else { return }
        playlists = saved
    }

    private func savePlaylists() {
        guard let data = try? JSONEncoder().encode(playlists) else { return }
        try? data.write(to: playlistsURL, options: .atomic)
    }
}
