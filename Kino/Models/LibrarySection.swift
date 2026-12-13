import Foundation

enum LibrarySection: String, CaseIterable, Identifiable, Hashable {
    case home
    case films
    case recent
    case homeVideos

    var id: String { rawValue }

    var title: String {
        switch self {
        case .home: "Startseite"
        case .films: "Filme"
        case .recent: "Zuletzt hinzugefügt"
        case .homeVideos: "Heimvideos"
        }
    }

    var icon: String {
        switch self {
        case .home: "house"
        case .films: "film"
        case .recent: "clock"
        case .homeVideos: "video"
        }
    }
}
