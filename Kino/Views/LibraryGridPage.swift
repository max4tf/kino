import SwiftUI
import SwiftData

struct LibraryGridPage: View {
    let section: LibrarySection?
    let search: String
    @Binding var offset: CGFloat
    @Query private var movies: [Movie]
    @Environment(\.layout) private var layout
    @State private var sort: LibrarySort = .recent

    var body: some View {
        TrackedScrollView(offset: $offset) {
            VStack(alignment: .leading, spacing: 28) {
                HStack(alignment: .lastTextBaseline, spacing: 16) {
                    VStack(alignment: .leading, spacing: 6) {
                        Text(heading)
                            .font(.system(size: layout.pageTitleSize, weight: .black))
                            .tracking(-0.8)
                            .lineLimit(1)
                        Text("\(filtered.count) Titel")
                            .font(.system(size: 14, weight: .medium))
                            .foregroundStyle(Theme.textSecondary)
                    }
                    Spacer()
                    Menu {
                        Picker("Sortieren", selection: $sort) {
                            ForEach(LibrarySort.allCases) { item in
                                Text(item.label).tag(item)
                            }
                        }
                        .pickerStyle(.inline)
                    } label: {
                        Label(sort.label, systemImage: "arrow.up.arrow.down")
                            .font(.system(size: 13, weight: .semibold))
                    }
                    .menuStyle(.borderlessButton)
                    .fixedSize()
                }

                if filtered.isEmpty {
                    emptyState
                } else {
                    LazyVGrid(
                        columns: Array(
                            repeating: GridItem(.fixed(layout.gridPosterWidth), spacing: layout.spacing, alignment: .top),
                            count: layout.gridColumns
                        ),
                        alignment: .leading,
                        spacing: layout.spacing * 2
                    ) {
                        ForEach(filtered, id: \.uid) { movie in
                            PosterCard(movie: movie, width: layout.gridPosterWidth)
                        }
                    }
                }
            }
            .padding(.horizontal, layout.gutter)
            .padding(.top, 104)
            .padding(.bottom, 56)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private var heading: String {
        if let section { return section.title }
        return "Suche: „\(search)“"
    }

    private var emptyState: some View {
        VStack(spacing: 14) {
            Image(systemName: search.isEmpty ? "film.stack" : "magnifyingglass")
                .font(.system(size: 40, weight: .light))
                .foregroundStyle(.white.opacity(0.35))
            Text(search.isEmpty ? "Hier ist noch nichts" : "Keine Treffer")
                .font(.system(size: 22, weight: .bold))
            Text(search.isEmpty
                 ? "Füg Filme hinzu oder leg bei einem Titel unter „Details“ fest, wo er erscheinen soll."
                 : "Versuch es mit einem anderen Titel oder Genre.")
                .font(.system(size: 14))
                .foregroundStyle(Theme.textSecondary)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity, minHeight: 360)
    }

    private var filtered: [Movie] {
        var list = movies
        switch section {
        case .films:
            list = list.filter { $0.kind == .film }
        case .homeVideos:
            list = list.filter { $0.kind == .home }
        case .recent:
            list = Array(list.sorted { $0.addedAt > $1.addedAt }.prefix(40))
        case .home, .none:
            break
        }
        if !search.isEmpty {
            list = list.filter {
                $0.title.localizedCaseInsensitiveContains(search)
                    || $0.genre.localizedCaseInsensitiveContains(search)
            }
        }
        switch sort {
        case .recent:
            list.sort { $0.addedAt > $1.addedAt }
        case .title:
            list.sort { $0.title.localizedStandardCompare($1.title) == .orderedAscending }
        case .year:
            list.sort { ($0.year ?? 0) > ($1.year ?? 0) }
        }
        return list
    }
}
