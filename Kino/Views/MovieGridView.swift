import SwiftUI
import SwiftData

struct MovieGridView: View {
    let section: LibrarySection?
    let search: String
    @Query(sort: \Movie.title) private var movies: [Movie]

    private let columns = [GridItem(.adaptive(minimum: 160, maximum: 180), spacing: 20, alignment: .top)]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                Text(heading)
                    .font(.system(size: 34, weight: .heavy))

                if filtered.isEmpty {
                    ContentUnavailableView(
                        search.isEmpty ? "Hier ist noch nichts" : "Keine Treffer",
                        systemImage: search.isEmpty ? "film" : "magnifyingglass",
                        description: Text(search.isEmpty ? "Füg Filme hinzu oder ändere bei einem Film „Ablegen unter“." : "Versuch es mit einem anderen Titel oder Genre.")
                    )
                    .frame(maxWidth: .infinity, minHeight: 360)
                } else {
                    LazyVGrid(columns: columns, alignment: .leading, spacing: 28) {
                        ForEach(filtered) { movie in
                            PosterCard(movie: movie)
                        }
                    }
                }
            }
            .padding(40)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private var heading: String {
        guard let section else { return "Suchergebnisse" }
        return section.title
    }

    private var filtered: [Movie] {
        var list = movies
        switch section {
        case .films:
            list = list.filter { $0.kind == .film }
        case .homeVideos:
            list = list.filter { $0.kind == .home }
        case .recent:
            list = Array(list.sorted { $0.addedAt > $1.addedAt }.prefix(30))
        case .home, .none:
            break
        }
        if !search.isEmpty {
            list = list.filter {
                $0.title.localizedCaseInsensitiveContains(search)
                    || $0.genre.localizedCaseInsensitiveContains(search)
            }
        }
        return list
    }
}
