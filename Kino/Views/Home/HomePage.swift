import SwiftUI
import SwiftData

struct HomePage: View {
    @Binding var offset: CGFloat
    @Query(sort: \Movie.addedAt, order: .reverse) private var movies: [Movie]
    @Environment(\.layout) private var layout

    var body: some View {
        if movies.isEmpty {
            EmptyLibraryView()
        } else {
            TrackedScrollView(offset: $offset) {
                VStack(alignment: .leading, spacing: 0) {
                    HeroCarousel(movies: Array(movies.prefix(5)))

                    VStack(alignment: .leading, spacing: layout.compact ? 6 : 14) {
                        let continuing = movies
                            .filter(\.isInProgress)
                            .sorted { ($0.lastPlayedAt ?? .distantPast) > ($1.lastPlayedAt ?? .distantPast) }
                        if !continuing.isEmpty {
                            Shelf(title: "Weiterschauen", items: continuing, itemWidth: layout.landscapeWidth) { movie in
                                LandscapeCard(movie: movie, width: layout.landscapeWidth)
                            }
                        }

                        Shelf(title: "Neu hinzugefügt", items: Array(movies.prefix(20)), itemWidth: layout.posterWidth) { movie in
                            PosterCard(movie: movie, width: layout.posterWidth)
                        }

                        let films = movies
                            .filter { $0.kind == .film }
                            .sorted { $0.title.localizedStandardCompare($1.title) == .orderedAscending }
                        if films.count > 1 {
                            Shelf(title: "Alle Filme", items: films, itemWidth: layout.posterWidth) { movie in
                                PosterCard(movie: movie, width: layout.posterWidth)
                            }
                        }

                        let homeVideos = movies.filter { $0.kind == .home }
                        if !homeVideos.isEmpty {
                            Shelf(title: "Heimvideos", items: homeVideos, itemWidth: layout.landscapeWidth) { movie in
                                LandscapeCard(movie: movie, width: layout.landscapeWidth)
                            }
                        }

                        LibraryFooter(count: movies.count)
                    }
                    .padding(.top, -76)
                }
            }
        }
    }
}

struct LibraryFooter: View {
    let count: Int
    @Environment(LibraryStore.self) private var library
    @Environment(\.layout) private var layout

    var body: some View {
        HStack(spacing: 14) {
            Text("\(count) Titel")
            if let free = library.freeSpaceText {
                Text("·")
                Text("\(free) frei")
            }
            Text("·")
            Button("Ordner öffnen") { library.openFolder() }
                .buttonStyle(.plain)
                .foregroundStyle(.white.opacity(0.8))
                .underline()
        }
        .font(.system(size: 12, weight: .medium))
        .foregroundStyle(.white.opacity(0.4))
        .padding(.horizontal, layout.gutter)
        .padding(.top, 28)
        .padding(.bottom, 48)
    }
}

struct EmptyLibraryView: View {
    @Environment(LibraryStore.self) private var library

    var body: some View {
        ZStack {
            RadialGradient(
                colors: [Theme.accent.opacity(0.18), .clear],
                center: .center,
                startRadius: 0,
                endRadius: 420
            )
            VStack(spacing: 20) {
                Image("Logo")
                    .resizable()
                    .scaledToFit()
                    .frame(width: 84, height: 84)
                    .shadow(color: Theme.accent.opacity(0.5), radius: 30)
                Text("Deine Mediathek ist noch leer")
                    .font(.system(size: 34, weight: .black))
                    .multilineTextAlignment(.center)
                Text("Zieh MP4-, M4V- oder MOV-Dateien in dieses Fenster.\nSie werden in \(library.folder.path) abgelegt.")
                    .font(.system(size: 15))
                    .multilineTextAlignment(.center)
                    .foregroundStyle(Theme.textSecondary)
                HStack(spacing: 12) {
                    Button {
                        library.requestImport = true
                    } label: {
                        Label("Filme hinzufügen", systemImage: "plus")
                    }
                    .buttonStyle(PrimaryButtonStyle())
                    Button {
                        library.openFolder()
                    } label: {
                        Label("Ordner öffnen", systemImage: "folder")
                    }
                    .buttonStyle(SecondaryButtonStyle())
                }
                .padding(.top, 8)
            }
            .padding(40)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
