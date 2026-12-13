import Foundation

enum LibrarySection: String, CaseIterable, Identifiable, Hashable {
    case home
    case films
    case homeVideos
    case recent

    var id: String { rawValue }

    var title: String {
        switch self {
        case .home: "Start"
        case .films: "Filme"
        case .homeVideos: "Heimvideos"
        case .recent: "Neu hinzugefügt"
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
