import SwiftUI
import SwiftData

struct HomeView: View {
    @Query(sort: \Movie.addedAt, order: .reverse) private var movies: [Movie]

    var body: some View {
        if movies.isEmpty {
            EmptyLibraryView()
        } else {
            ScrollView {
                VStack(alignment: .leading, spacing: 36) {
                    if let featured = movies.first {
                        HeroView(movie: featured)
                    }

                    let continuing = movies
                        .filter(\.isInProgress)
                        .sorted { ($0.lastPlayedAt ?? .distantPast) > ($1.lastPlayedAt ?? .distantPast) }
                    if !continuing.isEmpty {
                        ShelfView(title: "Weiterschauen") {
                            ForEach(continuing) { movie in
                                ContinueCard(movie: movie)
                            }
                        }
                    }

                    ShelfView(title: "Zuletzt hinzugefügt") {
                        ForEach(Array(movies.prefix(20))) { movie in
                            PosterCard(movie: movie)
                        }
                    }

                    let homeVideos = movies.filter { $0.kind == .home }
                    if !homeVideos.isEmpty {
                        ShelfView(title: "Heimvideos") {
                            ForEach(homeVideos) { movie in
                                ContinueCard(movie: movie)
                            }
                        }
                    }
                }
                .padding(.bottom, 48)
            }
            .ignoresSafeArea(edges: .top)
        }
    }
}

struct ShelfView<Content: View>: View {
    let title: String
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(title)
                .font(.title2.weight(.bold))
                .padding(.horizontal, 40)
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(alignment: .top, spacing: 18) {
                    content
                }
                .padding(.horizontal, 40)
                .padding(.vertical, 8)
            }
        }
    }
}

struct EmptyLibraryView: View {
    @Environment(LibraryStore.self) private var library

    var body: some View {
        VStack(spacing: 18) {
            Image(systemName: "film.stack")
                .font(.system(size: 56, weight: .light))
                .foregroundStyle(.secondary)
            Text("Noch keine Filme")
                .font(.largeTitle.weight(.heavy))
            Text("Zieh MP4-Dateien in dieses Fenster oder leg sie in den Ordner\n\(library.folder.path)")
                .multilineTextAlignment(.center)
                .foregroundStyle(.secondary)
            HStack(spacing: 12) {
                Button("Filme hinzufügen") { library.requestImport = true }
                    .buttonStyle(PrimaryButtonStyle())
                Button("Ordner öffnen") { library.openFolder() }
                    .buttonStyle(SecondaryButtonStyle())
            }
            .padding(.top, 6)
        }
        .padding(40)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
