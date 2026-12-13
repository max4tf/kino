import SwiftUI

struct ArtworkView: View {
    let movie: Movie
    @Environment(LibraryStore.self) private var library

    var body: some View {
        ZStack {
            Theme.tint(for: movie.title)
            if movie.hasThumbnail, let image = library.thumbnail(for: movie) {
                Image(nsImage: image)
                    .resizable()
                    .scaledToFill()
            } else {
                Image(systemName: movie.kind == .home ? "video" : "film")
                    .font(.system(size: 34, weight: .light))
                    .foregroundStyle(.white.opacity(0.45))
            }
        }
    }
}

struct PosterCard: View {
    let movie: Movie
    var width: CGFloat = 160
    @Environment(\.openWindow) private var openWindow
    @State private var hovering = false

    var body: some View {
        Button {
            openWindow(id: "player", value: movie.uid)
        } label: {
            Color.clear
                .frame(width: width, height: width * 1.5)
                .overlay { ArtworkView(movie: movie) }
                .overlay(alignment: .bottomLeading) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(movie.title)
                            .font(.system(size: 15, weight: .heavy))
                            .lineLimit(2)
                        if let year = movie.year {
                            Text(String(year))
                                .font(.caption2)
                                .foregroundStyle(.white.opacity(0.75))
                        }
                        if movie.isInProgress {
                            ProgressBar(value: movie.progress)
                                .padding(.top, 6)
                        }
                    }
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(12)
                    .background(
                        LinearGradient(colors: [.clear, .black.opacity(0.75)], startPoint: .top, endPoint: .bottom)
                    )
                }
                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                .shadow(color: .black.opacity(hovering ? 0.5 : 0), radius: 16, y: 8)
                .scaleEffect(hovering ? 1.04 : 1)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .modifier(MovieCardInteractions(movie: movie, hovering: $hovering))
    }
}

struct ContinueCard: View {
    let movie: Movie
    var width: CGFloat = 300
    @Environment(\.openWindow) private var openWindow
    @State private var hovering = false

    var body: some View {
        Button {
            openWindow(id: "player", value: movie.uid)
        } label: {
            VStack(alignment: .leading, spacing: 10) {
                Color.clear
                    .frame(width: width, height: width * 9 / 16)
                    .overlay { ArtworkView(movie: movie) }
                    .overlay(alignment: .bottom) {
                        if movie.progress > 0 {
                            ProgressBar(value: movie.progress)
                                .padding(12)
                        }
                    }
                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                    .shadow(color: .black.opacity(hovering ? 0.5 : 0), radius: 16, y: 8)
                    .scaleEffect(hovering ? 1.03 : 1)

                VStack(alignment: .leading, spacing: 2) {
                    Text(movie.title)
                        .font(.callout.weight(.semibold))
                        .lineLimit(1)
                    Text(movie.isInProgress ? movie.remainingText : movie.metaLine)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                .frame(width: width, alignment: .leading)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .modifier(MovieCardInteractions(movie: movie, hovering: $hovering))
    }
}

struct MovieCardInteractions: ViewModifier {
    let movie: Movie
    @Binding var hovering: Bool
    @State private var editing = false

    func body(content: Content) -> some View {
        content
            .onHover { inside in
                withAnimation(.easeOut(duration: 0.15)) { hovering = inside }
            }
            .contextMenu {
                MovieMenu(movie: movie, editing: $editing)
            }
            .sheet(isPresented: $editing) {
                MovieEditor(movie: movie)
            }
    }
}

struct MovieMenu: View {
    let movie: Movie
    @Binding var editing: Bool
    @Environment(LibraryStore.self) private var library
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        Button("Abspielen") {
            openWindow(id: "player", value: movie.uid)
        }
        if movie.position > 0 {
            Button("Von vorne abspielen") {
                movie.position = 0
                openWindow(id: "player", value: movie.uid)
            }
        }
        Button("Bearbeiten …") {
            editing = true
        }
        Divider()
        if movie.position > 0 {
            Button("Als ungesehen markieren") {
                movie.position = 0
                movie.lastPlayedAt = nil
            }
        }
        Button("Im Finder zeigen") {
            library.reveal(movie)
        }
    }
}
