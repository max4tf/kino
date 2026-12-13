import SwiftUI
import SwiftData

struct HomePage: View {
    @Binding var search: String
    let onImport: () -> Void
    @Query(sort: \Movie.addedAt, order: .reverse) private var movies: [Movie]
    @Environment(\.layout) private var layout

    var body: some View {
        if let featured = movies.first {
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    HeroView(movie: featured, search: $search, onImport: onImport)

                    VStack(alignment: .leading, spacing: 28) {
                        let continuing = movies
                            .filter(\.isInProgress)
                            .sorted { ($0.lastPlayedAt ?? .distantPast) > ($1.lastPlayedAt ?? .distantPast) }
                        if !continuing.isEmpty {
                            SectionView(title: "Weiterschauen") {
                                LazyVGrid(columns: columns(layout.landscapeColumns, spacing: 20), alignment: .leading, spacing: 20) {
                                    ForEach(continuing.prefix(layout.landscapeColumns), id: \.uid) { movie in
                                        ContinueCard(movie: movie)
                                    }
                                }
                            }
                        }

                        SectionView(title: "Zuletzt hinzugefügt") {
                            LazyVGrid(columns: columns(layout.posterColumns, spacing: 16), alignment: .leading, spacing: 16) {
                                ForEach(movies.prefix(layout.posterColumns), id: \.uid) { movie in
                                    PosterCard(movie: movie)
                                }
                            }
                        }
                    }
                    .padding(.horizontal, layout.gutter)
                    .padding(.top, 20)
                    .padding(.bottom, 40)
                }
            }
            .scrollIndicators(.automatic)
        } else {
            VStack(spacing: 0) {
                PageTopBar(search: $search, onImport: onImport)
                EmptyLibraryView(onImport: onImport)
            }
        }
    }
}

func columns(_ count: Int, spacing: CGFloat) -> [GridItem] {
    Array(repeating: GridItem(.flexible(), spacing: spacing, alignment: .top), count: count)
}

struct HeroView: View {
    let movie: Movie
    @Binding var search: String
    let onImport: () -> Void
    @Environment(\.layout) private var layout
    @Environment(\.openWindow) private var openWindow
    @State private var showDetails = false

    var body: some View {
        ZStack(alignment: .bottomLeading) {
            ArtworkView(movie: movie)

            LinearGradient(
                stops: [
                    .init(color: Theme.background.opacity(0), location: 0.45),
                    .init(color: Theme.background, location: 1)
                ],
                startPoint: .top,
                endPoint: .bottom
            )

            if movie.hasThumbnail {
                LinearGradient(
                    colors: [Theme.background.opacity(0.55), Theme.background.opacity(0)],
                    startPoint: .leading,
                    endPoint: .center
                )
            }

            VStack(alignment: .leading, spacing: 14) {
                Text("ZULETZT IMPORTIERT")
                    .font(.system(size: 12, weight: .bold))
                    .tracking(1.44)
                    .foregroundStyle(Theme.accent)
                Text(movie.title)
                    .font(.system(size: layout.heroTitleSize, weight: .heavy))
                    .tracking(-layout.heroTitleSize * 0.03)
                    .lineLimit(2)
                    .minimumScaleFactor(0.6)
                    .foregroundStyle(Theme.text)
                MetaRow(movie: movie)
                HStack(spacing: 12) {
                    Button {
                        openWindow(id: "player", value: movie.uid)
                    } label: {
                        HStack(spacing: 8) {
                            Image(systemName: "play.fill")
                                .font(.system(size: 13))
                            Text(movie.isInProgress ? "Weiterschauen" : "Abspielen")
                        }
                    }
                    .buttonStyle(PrimaryButtonStyle())

                    Button("Details") {
                        showDetails = true
                    }
                    .buttonStyle(SecondaryButtonStyle())
                }
                .padding(.top, 6)
            }
            .frame(maxWidth: 560, alignment: .leading)
            .padding(.leading, layout.gutter)
            .padding(.bottom, 36)
        }
        .frame(maxWidth: .infinity)
        .frame(height: layout.heroHeight)
        .clipped()
        .overlay(alignment: .top) {
            PageTopBar(search: $search, onImport: onImport)
        }
        .sheet(isPresented: $showDetails) {
            MovieDetailSheet(movie: movie)
        }
    }
}

struct EmptyLibraryView: View {
    let onImport: () -> Void
    @Environment(LibraryStore.self) private var library

    var body: some View {
        VStack(spacing: 16) {
            Image(systemName: "film.stack")
                .font(.system(size: 52, weight: .light))
                .foregroundStyle(Theme.textSecondary)
            Text("Noch keine Filme")
                .font(.system(size: 32, weight: .heavy))
                .tracking(-0.64)
                .foregroundStyle(Theme.text)
            Text("Importier eine DVD oder zieh MP4-Dateien in dieses Fenster.")
                .font(.system(size: 14))
                .foregroundStyle(Theme.textSecondary)
                .multilineTextAlignment(.center)
            HStack(spacing: 12) {
                Button(action: onImport) {
                    HStack(spacing: 8) {
                        Image(systemName: "opticaldisc")
                        Text("DVD importieren")
                    }
                }
                .buttonStyle(PrimaryButtonStyle())
                Button("Dateien hinzufügen") {
                    library.requestImport = true
                }
                .buttonStyle(SecondaryButtonStyle())
            }
            .padding(.top, 8)
        }
        .padding(40)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
