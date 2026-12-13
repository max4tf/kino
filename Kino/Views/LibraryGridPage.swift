import SwiftUI
import SwiftData

struct LibraryGridPage: View {
    let item: SidebarItem?
    @Binding var search: String
    let onImport: () -> Void
    @Query private var movies: [Movie]
    @Environment(\.layout) private var layout
    @State private var sort: LibrarySort = .recent

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                PageTopBar(search: $search, onImport: onImport)
                header
                    .padding(.horizontal, layout.gutter)
                    .padding(.top, 14)
                    .padding(.bottom, 24)
                content
                    .padding(.horizontal, layout.gutter)
                    .padding(.bottom, 40)
            }
        }
    }

    private var header: some View {
        HStack(alignment: .lastTextBaseline, spacing: 14) {
            Text(heading)
                .font(.system(size: 32, weight: .heavy))
                .tracking(-0.64)
                .foregroundStyle(Theme.text)
                .lineLimit(1)
            Text("\(filtered.count) Titel")
                .font(.system(size: 14))
                .foregroundStyle(Theme.textSecondary)
            Spacer()
            if item != .genres {
                Menu {
                    Picker("Sortieren", selection: $sort) {
                        ForEach(LibrarySort.allCases) { option in
                            Text(option.label).tag(option)
                        }
                    }
                    .pickerStyle(.inline)
                } label: {
                    Text(sort.label)
                        .font(.system(size: 13, weight: .semibold))
                }
                .menuStyle(.borderlessButton)
                .fixedSize()
            }
        }
    }

    @ViewBuilder
    private var content: some View {
        if filtered.isEmpty {
            emptyState
        } else if item == .genres && search.isEmpty {
            VStack(alignment: .leading, spacing: 32) {
                ForEach(genreGroups, id: \.name) { group in
                    SectionView(title: group.name) {
                        posterGrid(group.movies)
                    }
                }
            }
        } else if item == .homeVideos && search.isEmpty {
            LazyVGrid(columns: columns(layout.landscapeColumns, spacing: 20), alignment: .leading, spacing: 24) {
                ForEach(filtered, id: \.uid) { movie in
                    ContinueCard(movie: movie)
                }
            }
        } else {
            posterGrid(filtered)
        }
    }

    private func posterGrid(_ list: [Movie]) -> some View {
        LazyVGrid(columns: columns(layout.posterColumns, spacing: 16), alignment: .leading, spacing: 16) {
            ForEach(list, id: \.uid) { movie in
                PosterCard(movie: movie)
            }
        }
    }

    private var emptyState: some View {
        VStack(spacing: 12) {
            Image(systemName: search.isEmpty ? "film" : "magnifyingglass")
                .font(.system(size: 36, weight: .light))
                .foregroundStyle(Theme.textSecondary)
            Text(search.isEmpty ? "Hier ist noch nichts" : "Keine Treffer")
                .font(.system(size: 20, weight: .bold))
                .foregroundStyle(Theme.text)
            Text(search.isEmpty
                 ? "Importier eine DVD oder leg bei einem Titel unter „Details“ fest, wo er erscheinen soll."
                 : "Versuch es mit einem anderen Titel oder Genre.")
                .font(.system(size: 14))
                .foregroundStyle(Theme.textSecondary)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity, minHeight: 320)
    }

    private var heading: String {
        if !search.isEmpty { return "Suche: „\(search)“" }
        return item?.title ?? "Mediathek"
    }

    private var genreGroups: [(name: String, movies: [Movie])] {
        let grouped = Dictionary(grouping: filtered) { movie in
            movie.genre.trimmingCharacters(in: .whitespaces).isEmpty ? "Ohne Genre" : movie.genre
        }
        return grouped
            .map { (name: $0.key, movies: $0.value.sorted { $0.title.localizedStandardCompare($1.title) == .orderedAscending }) }
            .sorted { lhs, rhs in
                if lhs.name == "Ohne Genre" { return false }
                if rhs.name == "Ohne Genre" { return true }
                return lhs.name.localizedStandardCompare(rhs.name) == .orderedAscending
            }
    }

    private var filtered: [Movie] {
        var list = movies
        if !search.isEmpty {
            list = list.filter {
                $0.title.localizedCaseInsensitiveContains(search)
                    || $0.genre.localizedCaseInsensitiveContains(search)
            }
        } else {
            switch item {
            case .films:
                list = list.filter { $0.kind == .film }
            case .homeVideos:
                list = list.filter { $0.kind == .home }
            default:
                break
            }
        }
        let order: LibrarySort = (item == .recent && search.isEmpty) ? .recent : sort
        switch order {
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
