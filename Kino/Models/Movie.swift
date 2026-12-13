import Foundation
import SwiftData

enum MovieKind: String, Codable, CaseIterable, Identifiable {
    case film
    case home

    var id: String { rawValue }

    var label: String {
        switch self {
        case .film: "Filme"
        case .home: "Heimvideos"
        }
    }

    var singular: String {
        switch self {
        case .film: "Film"
        case .home: "Heimvideo"
        }
    }
}

@Model
final class Movie {
    @Attribute(.unique) var uid: UUID
    @Attribute(.unique) var fileName: String
    var title: String
    var year: Int?
    var genre: String
    var kindRaw: String
    var addedAt: Date
    var duration: Double
    var position: Double
    var lastPlayedAt: Date?
    var hasThumbnail: Bool
    var hasCover: Bool = false

    init(fileName: String, title: String, year: Int?) {
        self.uid = UUID()
        self.fileName = fileName
        self.title = title
        self.year = year
        self.genre = ""
        self.kindRaw = MovieKind.film.rawValue
        self.addedAt = .now
        self.duration = 0
        self.position = 0
        self.lastPlayedAt = nil
        self.hasThumbnail = false
    }

    var kind: MovieKind {
        get { MovieKind(rawValue: kindRaw) ?? .film }
        set { kindRaw = newValue.rawValue }
    }

    var progress: Double {
        guard duration > 0 else { return 0 }
        return min(position / duration, 1)
    }

    var isInProgress: Bool {
        position > 60 && progress < 0.95
    }

    var remainingText: String {
        "Noch \(max(duration - position, 0).runtimeText)"
    }

    var metaLine: String {
        var parts: [String] = []
        parts.append(genre.isEmpty ? kind.singular : genre)
        if let year { parts.append(String(year)) }
        if duration > 0 { parts.append(duration.runtimeText) }
        return parts.joined(separator: " · ")
    }
}

extension Double {
    var runtimeText: String {
        let totalMinutes = Int((self / 60).rounded())
        let hours = totalMinutes / 60
        let minutes = totalMinutes % 60
        if hours > 0 {
            return "\(hours) Std. \(String(format: "%02d", minutes)) Min."
        }
        return "\(minutes) Min."
    }
}
