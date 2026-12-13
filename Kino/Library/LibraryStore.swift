import AppKit
import AVFoundation
import Foundation
import Observation
import SwiftData
import UniformTypeIdentifiers

struct StorageInfo {
    let used: Int64
    let total: Int64

    var fraction: Double {
        total > 0 ? Double(used) / Double(total) : 0
    }
}

@Observable
@MainActor
final class LibraryStore {
    static let videoExtensions: Set<String> = [
        "mp4", "m4v", "mov", "mkv", "avi", "webm", "m2ts", "mts", "ts",
        "mpg", "mpeg", "vob", "wmv", "flv"
    ]
    static let appleExtensions: Set<String> = ["mp4", "m4v", "mov"]

    let folder: URL
    let thumbnailFolder: URL
    var isScanning = false
    var requestImport = false
    var thumbnailVersion = 0
    var discImagesInFolder: [URL] = []

    @ObservationIgnored private let cache = NSCache<NSString, NSImage>()
    @ObservationIgnored private var probed: Set<UUID> = []

    init() {
        let movies = FileManager.default.urls(for: .moviesDirectory, in: .userDomainMask)[0]
        folder = movies.appendingPathComponent("Kino", isDirectory: true)
        thumbnailFolder = folder.appendingPathComponent(".thumbnails", isDirectory: true)
        try? FileManager.default.createDirectory(at: thumbnailFolder, withIntermediateDirectories: true)
    }

    func fileURL(for movie: Movie) -> URL {
        folder.appendingPathComponent(movie.fileName)
    }

    func thumbnailURL(for movie: Movie) -> URL {
        thumbnailFolder.appendingPathComponent("\(movie.uid.uuidString).jpg")
    }

    func coverURL(for movie: Movie) -> URL {
        thumbnailFolder.appendingPathComponent("\(movie.uid.uuidString)-cover.jpg")
    }

    func cover(for movie: Movie) -> NSImage? {
        guard movie.hasCover else { return nil }
        let key = "\(movie.uid.uuidString)-cover-\(thumbnailVersion)" as NSString
        if let image = cache.object(forKey: key) { return image }
        guard let image = NSImage(contentsOf: coverURL(for: movie)) else { return nil }
        cache.setObject(image, forKey: key)
        return image
    }

    func setCover(_ image: NSImage, for movie: Movie) -> Bool {
        guard let tiff = image.tiffRepresentation,
              let bitmap = NSBitmapImageRep(data: tiff),
              let data = bitmap.representation(using: .jpeg, properties: [.compressionFactor: 0.88]),
              (try? data.write(to: coverURL(for: movie))) != nil
        else { return false }
        movie.hasCover = true
        thumbnailVersion += 1
        return true
    }

    func removeCover(for movie: Movie) {
        try? FileManager.default.removeItem(at: coverURL(for: movie))
        movie.hasCover = false
        thumbnailVersion += 1
    }

    func thumbnail(for movie: Movie) -> NSImage? {
        let key = "\(movie.uid.uuidString)-\(thumbnailVersion)" as NSString
        if let image = cache.object(forKey: key) { return image }
        guard let image = NSImage(contentsOf: thumbnailURL(for: movie)) else { return nil }
        cache.setObject(image, forKey: key)
        return image
    }

    func scan(context: ModelContext) async {
        guard !isScanning else { return }
        isScanning = true
        defer { isScanning = false }

        let fileManager = FileManager.default
        let files = (try? fileManager.contentsOfDirectory(
            at: folder,
            includingPropertiesForKeys: [.creationDateKey],
            options: [.skipsHiddenFiles]
        )) ?? []
        let videos = files.filter { Self.videoExtensions.contains($0.pathExtension.lowercased()) }
        let discImages = files.filter { $0.pathExtension.lowercased() == "iso" }
        if discImages != discImagesInFolder {
            discImagesInFolder = discImages
        }
        let names = Set(videos.map(\.lastPathComponent))

        let existing = (try? context.fetch(FetchDescriptor<Movie>())) ?? []
        var byName = Dictionary(existing.map { ($0.fileName, $0) }, uniquingKeysWith: { first, _ in first })

        for movie in existing where !names.contains(movie.fileName) {
            try? fileManager.removeItem(at: thumbnailURL(for: movie))
            byName[movie.fileName] = nil
            context.delete(movie)
        }

        for url in videos where byName[url.lastPathComponent] == nil {
            let parsed = Self.parse(url.deletingPathExtension().lastPathComponent)
            let movie = Movie(fileName: url.lastPathComponent, title: parsed.title, year: parsed.year)
            if let created = try? url.resourceValues(forKeys: [.creationDateKey]).creationDate {
                movie.addedAt = created
            }
            context.insert(movie)
            byName[movie.fileName] = movie
        }
        try? context.save()

        for movie in byName.values where movie.duration == 0 || !movie.hasThumbnail {
            await analyze(movie)
        }
        try? context.save()
    }

    func reveal(_ movie: Movie) {
        NSWorkspace.shared.activateFileViewerSelecting([fileURL(for: movie)])
    }

    var freeSpaceText: String? {
        guard let bytes = try? folder
            .resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey])
            .volumeAvailableCapacityForImportantUsage
        else { return nil }
        return ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file)
    }

    func storageInfo() -> StorageInfo? {
        guard let values = try? folder.resourceValues(forKeys: [
            .volumeTotalCapacityKey,
            .volumeAvailableCapacityForImportantUsageKey
        ]),
        let total = values.volumeTotalCapacity,
        let available = values.volumeAvailableCapacityForImportantUsage,
        total > 0
        else { return nil }
        let totalBytes = Int64(total)
        return StorageInfo(used: max(totalBytes - available, 0), total: totalBytes)
    }

    func moveToTrash(_ movie: Movie, context: ModelContext) {
        try? FileManager.default.trashItem(at: fileURL(for: movie), resultingItemURL: nil)
        try? FileManager.default.removeItem(at: thumbnailURL(for: movie))
        try? FileManager.default.removeItem(at: coverURL(for: movie))
        context.delete(movie)
        try? context.save()
    }

    func openFolder() {
        NSWorkspace.shared.open(folder)
    }

    private func analyze(_ movie: Movie) async {
        let url = fileURL(for: movie)
        if Self.appleExtensions.contains(url.pathExtension.lowercased()) {
            await analyzeWithAVFoundation(movie)
        }
        guard movie.duration == 0 || !movie.hasThumbnail, !probed.contains(movie.uid) else { return }
        probed.insert(movie.uid)
        let result = await MediaProbe.analyze(url, thumbnailTo: thumbnailURL(for: movie))
        if movie.duration == 0, let duration = result.duration {
            movie.duration = duration
        }
        if !movie.hasThumbnail, result.hasThumbnail {
            movie.hasThumbnail = true
            thumbnailVersion += 1
        }
    }

    private func analyzeWithAVFoundation(_ movie: Movie) async {
        let asset = AVURLAsset(url: fileURL(for: movie))

        if movie.duration == 0, let duration = try? await asset.load(.duration) {
            let seconds = duration.seconds
            movie.duration = seconds.isFinite ? seconds : 0
        }

        guard !movie.hasThumbnail else { return }
        let generator = AVAssetImageGenerator(asset: asset)
        generator.appliesPreferredTrackTransform = true
        generator.maximumSize = CGSize(width: 1280, height: 720)
        let time = CMTime(seconds: max(movie.duration * 0.2, 1), preferredTimescale: 600)

        guard let result = try? await generator.image(at: time) else { return }
        let bitmap = NSBitmapImageRep(cgImage: result.image)
        guard let data = bitmap.representation(using: .jpeg, properties: [.compressionFactor: 0.82]) else { return }
        if (try? data.write(to: thumbnailURL(for: movie))) != nil {
            movie.hasThumbnail = true
            thumbnailVersion += 1
        }
    }

    static func parse(_ name: String) -> (title: String, year: Int?) {
        let cleaned = name
            .replacingOccurrences(of: "_", with: " ")
            .replacingOccurrences(of: ".", with: " ")
            .trimmingCharacters(in: .whitespaces)
        if let match = cleaned.firstMatch(of: #/^(.*?)[\s\-]*\(?((?:19|20)\d{2})\)?$/#) {
            let title = String(match.1).trimmingCharacters(in: .whitespaces)
            return (title.isEmpty ? cleaned : title, Int(match.2))
        }
        return (cleaned, nil)
    }
}
