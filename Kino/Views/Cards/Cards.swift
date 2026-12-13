import SwiftUI

struct ArtworkView: View {
    enum Style {
        case poster
        case landscape
    }

    let movie: Movie
    var style: Style = .landscape
    @Environment(LibraryStore.self) private var library

    private var image: NSImage? {
        switch style {
        case .poster:
            return library.cover(for: movie) ?? (movie.hasThumbnail ? library.thumbnail(for: movie) : nil)
        case .landscape:
            return (movie.hasThumbnail ? library.thumbnail(for: movie) : nil) ?? library.cover(for: movie)
        }
    }

    var body: some View {
        let palette = Theme.palette(for: movie.title)
        GeometryReader { geometry in
            ZStack(alignment: .topLeading) {
                palette.background
                if let image {
                    Image(nsImage: image)
                        .resizable()
                        .scaledToFill()
                        .frame(width: geometry.size.width, height: geometry.size.height)
                        .clipped()
                } else {
                    let size = min(geometry.size.width, geometry.size.height) * 0.62
                    Circle()
                        .fill(palette.shape)
                        .frame(width: size, height: size)
                        .offset(x: geometry.size.width * 0.17, y: geometry.size.height * 0.15)
                }
            }
        }
    }
}

struct PlayBadge: View {
    var body: some View {
        Image(systemName: "play.fill")
            .font(.system(size: 16, weight: .bold))
            .foregroundStyle(Theme.background)
            .offset(x: 1.5)
            .frame(width: 44, height: 44)
            .background(Theme.text, in: Circle())
            .shadow(color: .black.opacity(0.4), radius: 10, y: 4)
            .transition(.scale(scale: 0.8).combined(with: .opacity))
    }
}

struct PosterCard: View {
    let movie: Movie
    @Environment(\.openWindow) private var openWindow
    @State private var hovering = false
    @State private var showDetails = false

    var body: some View {
        Color.clear
            .aspectRatio(2 / 3, contentMode: .fit)
            .overlay { ArtworkView(movie: movie, style: .poster) }
            .overlay {
                if movie.hasThumbnail && !movie.hasCover {
                    LinearGradient(
                        stops: [
                            .init(color: .clear, location: 0.5),
                            .init(color: .black.opacity(0.75), location: 1)
                        ],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                }
            }
            .overlay {
                if hovering {
                    ZStack {
                        Color.black.opacity(0.25)
                        PlayBadge()
                    }
                }
            }
            .overlay(alignment: .bottomLeading) {
                if !movie.hasCover {
                VStack(alignment: .leading, spacing: 2) {
                    Text(movie.title)
                        .font(.system(size: 15, weight: .heavy))
                        .tracking(-0.15)
                        .lineLimit(2)
                        .foregroundStyle(.white)
                    if let year = movie.year {
                        Text(String(year))
                            .font(.system(size: 11))
                            .foregroundStyle(.white.opacity(0.75))
                    }
                }
                .padding(12)
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            .scaleEffect(hovering ? 1.03 : 1)
            .contentShape(Rectangle())
            .onTapGesture {
                openWindow(id: "player", value: movie.uid)
            }
            .modifier(CardInteractions(movie: movie, hovering: $hovering, showDetails: $showDetails))
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.isButton)
            .accessibilityAction { openWindow(id: "player", value: movie.uid) }
    }
}

struct ContinueCard: View {
    let movie: Movie
    @Environment(\.openWindow) private var openWindow
    @State private var hovering = false
    @State private var showDetails = false

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Color.clear
                .aspectRatio(16 / 9, contentMode: .fit)
                .overlay { ArtworkView(movie: movie) }
                .overlay {
                    if hovering {
                        ZStack {
                            Color.black.opacity(0.25)
                            PlayBadge()
                        }
                    }
                }
                .overlay(alignment: .bottom) {
                    if movie.progress > 0 {
                        ProgressBar(value: movie.progress)
                            .padding(.horizontal, 12)
                            .padding(.bottom, 10)
                    }
                }
                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                .scaleEffect(hovering ? 1.02 : 1)

            VStack(alignment: .leading, spacing: 2) {
                Text(movie.title)
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(Theme.text)
                    .lineLimit(1)
                Text(subtitle)
                    .font(.system(size: 12))
                    .foregroundStyle(Theme.textSecondary)
                    .lineLimit(1)
            }
        }
        .contentShape(Rectangle())
        .onTapGesture {
            openWindow(id: "player", value: movie.uid)
        }
        .modifier(CardInteractions(movie: movie, hovering: $hovering, showDetails: $showDetails))
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { openWindow(id: "player", value: movie.uid) }
    }

    private var subtitle: String {
        let detail = movie.isInProgress ? movie.remainingText : movie.metaLine
        if movie.kind == .home && movie.isInProgress {
            return "Heimvideo · \(detail)"
        }
        return detail
    }
}

struct CardInteractions: ViewModifier {
    let movie: Movie
    @Binding var hovering: Bool
    @Binding var showDetails: Bool

    func body(content: Content) -> some View {
        content
            .onHover { inside in
                withAnimation(.easeOut(duration: 0.18)) {
                    hovering = inside
                }
            }
            .contextMenu {
                MovieMenu(movie: movie, showDetails: $showDetails)
            }
            .sheet(isPresented: $showDetails) {
                MovieDetailSheet(movie: movie)
            }
    }
}

struct MovieMenu: View {
    let movie: Movie
    @Binding var showDetails: Bool
    @Environment(LibraryStore.self) private var library
    @Environment(\.openWindow) private var openWindow
    @Environment(\.modelContext) private var context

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
        Button("Details …") {
            showDetails = true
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
        Divider()
        Button("In den Papierkorb legen", role: .destructive) {
            library.moveToTrash(movie, context: context)
        }
    }
}
