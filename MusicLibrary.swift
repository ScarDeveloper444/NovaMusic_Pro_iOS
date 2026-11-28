import Foundation
import AVFoundation
import UIKit
import UniformTypeIdentifiers
import CryptoKit

extension Notification.Name {
    static let novaTrackRemoved = Notification.Name("novaTrackRemoved")
    static let novaTrackStarted = Notification.Name("novaTrackStarted")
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
    @Published var importMessage: String?
    @Published var isImporting = false

    nonisolated static let supportedExtensions: Set<String> = [
        "mp3", "m4a", "aac", "wav", "flac", "alac", "aiff", "aif", "caf", "mp4"
    ]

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

    func importFiles(_ urls: [URL]) async {
        guard !urls.isEmpty else { return }
        isImporting = true
        defer { isImporting = false }

        var imported = 0
        var duplicates = 0
        var skipped = 0
        var existingHashes = Set(tracks.compactMap(\.contentHash))

        for source in urls {
            let hasAccess = source.startAccessingSecurityScopedResource()
            defer { if hasAccess { source.stopAccessingSecurityScopedResource() } }

            let ext = source.pathExtension.lowercased()
            guard Self.supportedExtensions.contains(ext) else {
                skipped += 1
                continue
            }

            let tempURL = FileManager.default.temporaryDirectory
                .appendingPathComponent("\(UUID().uuidString).\(ext)")

            do {
                if FileManager.default.fileExists(atPath: tempURL.path) {
                    try FileManager.default.removeItem(at: tempURL)
                }
                try FileManager.default.copyItem(at: source, to: tempURL)

                let hash = Self.sha256Hex(of: tempURL)
                if let hash, existingHashes.contains(hash) {
                    try? FileManager.default.removeItem(at: tempURL)
                    duplicates += 1
                    continue
                }

                let filename = "\(UUID().uuidString).\(ext)"
                let destination = Self.musicFolder.appendingPathComponent(filename)
                try FileManager.default.moveItem(at: tempURL, to: destination)

                // Clean up iOS Inbox copies when opened via "Open in Nova"
                if source.path.contains("/Documents/Inbox/") {
                    try? FileManager.default.removeItem(at: source)
                }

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

                let title = await metadataString(.commonIdentifierTitle)
                    ?? source.deletingPathExtension().lastPathComponent
                let artist = await metadataString(.commonIdentifierArtist) ?? "Artista desconocido"
                let album = await metadataString(.commonIdentifierAlbumName) ?? "Álbum desconocido"

                var artworkFilename: String?
                if let item = AVMetadataItem.metadataItems(
                    from: metadata, filteredByIdentifier: .commonIdentifierArtwork
                ).first, let rawData = try? await item.load(.dataValue) {
                    artworkFilename = Self.saveOptimizedArtwork(from: rawData)
                }

                let track = Track(
                    id: UUID(),
                    filename: filename,
                    title: title,
                    artist: artist,
                    album: album,
                    duration: seconds.isFinite ? seconds : 0,
                    artworkFilename: artworkFilename,
                    artworkData: nil,
                    isFavorite: false,
                    dateAdded: Date(),
                    playCount: 0,
                    contentHash: hash
                )

                tracks.insert(track, at: 0)
                if let hash { existingHashes.insert(hash) }
                imported += 1
            } catch {
                try? FileManager.default.removeItem(at: tempURL)
                skipped += 1
            }
        }

        if imported > 0 {
            saveIndex()
        }

        if imported > 0 && duplicates > 0 {
            importMessage = "\(imported) añadidas (\(duplicates) duplicadas omitidas)."
        } else if imported > 0 {
            importMessage = imported == 1 ? "1 canción añadida a Nova." : "\(imported) canciones añadidas a Nova."
        } else if duplicates > 0 {
            importMessage = duplicates == 1 ? "Esta canción ya está en tu biblioteca." : "Esas canciones ya están en tu biblioteca."
        } else if skipped > 0 {
            importMessage = "Usa formatos de audio compatibles (MP3, M4A, WAV, FLAC, AAC)."
        }
    }

    func scanDocumentsDropFolder() async {
        let fm = FileManager.default
        guard let items = try? fm.contentsOfDirectory(at: Self.documentsFolder, includingPropertiesForKeys: nil) else {
            return
        }
        let audioFiles = items.filter {
            !$0.hasDirectoryPath && Self.supportedExtensions.contains($0.pathExtension.lowercased())
        }
        guard !audioFiles.isEmpty else { return }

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
        importMessage = "Caché optimizada correctamente."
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

    nonisolated private static func saveOptimizedArtwork(from data: Data) -> String? {
        guard let image = UIImage(data: data) else { return nil }
        let maxDimension: CGFloat = 900
        let size = image.size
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
