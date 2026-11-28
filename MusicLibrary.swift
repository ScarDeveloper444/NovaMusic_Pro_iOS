import Foundation
import AVFoundation
import UIKit
import UniformTypeIdentifiers

struct Track: Identifiable, Codable, Equatable {
    let id: UUID
    let filename: String
    var title: String
    var artist: String
    var album: String
    var duration: Double
    var artworkData: Data?

    var url: URL { MusicLibrary.musicFolder.appendingPathComponent(filename) }
    var artwork: UIImage? {
        guard let artworkData else { return nil }
        return UIImage(data: artworkData)
    }
}

@MainActor
final class MusicLibrary: ObservableObject {
    @Published private(set) var tracks: [Track] = []
    @Published var importMessage: String?
    @Published var isImporting = false

    private let indexURL = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("nova-library.json")

    nonisolated static var musicFolder: URL {
        let folder = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("NovaAudio", isDirectory: true)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder
    }

    init() { loadIndex() }

    func importFiles(_ urls: [URL]) async {
        guard !urls.isEmpty else { return }
        isImporting = true
        defer { isImporting = false }

        var imported = 0
        var skipped = 0

        for source in urls {
            let hasAccess = source.startAccessingSecurityScopedResource()
            defer { if hasAccess { source.stopAccessingSecurityScopedResource() } }

            guard source.pathExtension.lowercased() == "mp3" else {
                skipped += 1
                continue
            }

            let filename = "\(UUID().uuidString).mp3"
            let destination = Self.musicFolder.appendingPathComponent(filename)

            do {
                try FileManager.default.copyItem(at: source, to: destination)
                let asset = AVURLAsset(url: destination)
                let durationValue = try? await asset.load(.duration)
                let seconds = durationValue?.seconds ?? 0
                let metadata = (try? await asset.load(.commonMetadata)) ?? []

                func metadataString(_ identifier: AVMetadataIdentifier) async -> String? {
                    guard let item = AVMetadataItem.metadataItems(
                        from: metadata, filteredByIdentifier: identifier
                    ).first else { return nil }
                    return try? await item.load(.stringValue)
                }

                let title = await metadataString(.commonIdentifierTitle)
                    ?? source.deletingPathExtension().lastPathComponent
                let artist = await metadataString(.commonIdentifierArtist) ?? "Artista desconocido"
                let album = await metadataString(.commonIdentifierAlbumName) ?? "Álbum desconocido"

                var artworkData: Data?
                if let item = AVMetadataItem.metadataItems(
                    from: metadata, filteredByIdentifier: .commonIdentifierArtwork
                ).first {
                    artworkData = try? await item.load(.dataValue)
                }

                tracks.append(Track(
                    id: UUID(),
                    filename: filename,
                    title: title,
                    artist: artist,
                    album: album,
                    duration: seconds.isFinite ? seconds : 0,
                    artworkData: artworkData
                ))
                imported += 1
            } catch {
                importMessage = "No se pudo importar \(source.lastPathComponent)."
            }
        }

        saveIndex()
        if imported > 0 {
            importMessage = imported == 1 ? "1 canción añadida a Nova." : "\(imported) canciones añadidas a Nova."
        } else if skipped > 0 {
            importMessage = "Selecciona archivos MP3 para añadir música."
        }
    }

    func remove(_ track: Track) {
        try? FileManager.default.removeItem(at: track.url)
        tracks.removeAll { $0.id == track.id }
        saveIndex()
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
}
