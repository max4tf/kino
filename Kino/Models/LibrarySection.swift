import Foundation

enum SidebarItem: String, CaseIterable, Identifiable, Hashable {
    case home
    case films
    case recent
    case genres
    case homeVideos
    case dvd

    static let library: [SidebarItem] = [.home, .films, .recent, .genres, .homeVideos]

    var id: String { rawValue }

    var title: String {
        switch self {
        case .home: "Startseite"
        case .films: "Filme"
        case .recent: "Zuletzt hinzugefügt"
        case .genres: "Genres"
        case .homeVideos: "Heimvideos"
        case .dvd: "DVD-Laufwerk"
        }
    }

    var icon: String {
        switch self {
        case .home: "house"
        case .films: "film"
        case .recent: "clock"
        case .genres: "square.grid.2x2"
        case .homeVideos: "video"
        case .dvd: "opticaldisc"
        }
    }
}

enum LibrarySort: String, CaseIterable, Identifiable {
    case recent
    case title
    case year

    var id: String { rawValue }

    var label: String {
        switch self {
        case .recent: "Neueste zuerst"
        case .title: "Titel A–Z"
        case .year: "Erscheinungsjahr"
        }
    }
}
