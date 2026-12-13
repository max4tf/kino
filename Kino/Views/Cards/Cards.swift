import SwiftUI

struct ArtworkView: View {
    let movie: Movie
    @Environment(LibraryStore.self) private var library

    var body: some View {
        ZStack {
            LinearGradient(
                colors: [Theme.tint(for: movie.title), Theme.surface],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
            if movie.hasThumbnail, let image = library.thumbnail(for: movie) {
                Image(nsImage: image)
                    .resizable()
                    .scaledToFill()
            } else {
                Image(systemName: movie.kind == .home ? "video.fill" : "film.fill")
                    .font(.system(size: 30, weight: .regular))
                    .foregroundStyle(.white.opacity(0.28))
            }
        }
    }
}

struct PlayBadge: View {
    var size: CGFloat = 46

    var body: some View {
        Image(systemName: "play.fill")
            .font(.system(size: size * 0.36, weight: .bold))
            .foregroundStyle(.white)
            .offset(x: size * 0.04)
            .frame(width: size, height: size)
            .background(Theme.accent, in: Circle())
            .shadow(color: .black.opacity(0.45), radius: 10, y: 4)
            .transition(.scale(scale: 0.7).combined(with: .opacity))
    }
}

struct InfoButton: View {
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: "info")
                .font(.system(size: 12, weight: .heavy))
                .foregroundStyle(.white)
                .frame(width: 28, height: 28)
                .background(.black.opacity(0.6), in: Circle())
                .overlay(Circle().strokeBorder(.white.opacity(0.6)))
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .help("Details")
        .accessibilityLabel("Details")
        .transition(.opacity)
    }
}

struct PosterCard: View {
    let movie: Movie
    let width: CGFloat
    @Environment(\.openWindow) private var openWindow
    @State private var hovering = false
    @State private var showDetails = false

    var body: some View {
        Color.clear
            .frame(width: width, height: width * 1.5)
            .overlay { ArtworkView(movie: movie) }
            .overlay {
                LinearGradient(
                    stops: [
                        .init(color: .clear, location: 0.42),
                        .init(color: .black.opacity(0.92), location: 1)
                    ],
                    startPoint: .top,
                    endPoint: .bottom
                )
            }
            .overlay(alignment: .bottomLeading) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(movie.title)
                        .font(.system(size: max(13, width * 0.085), weight: .heavy))
                        .lineLimit(2)
                        .foregroundStyle(.white)
                    if hovering {
                        Text(movie.metaLine)
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(.white.opacity(0.75))
                            .lineLimit(1)
                    }
                }
                .padding(12)
                .padding(.bottom, movie.isInProgress ? 6 : 0)
            }
            .overlay(alignment: .bottom) {
                if movie.isInProgress {
                    ProgressBar(value: movie.progress, height: 3)
                        .padding(.horizontal, 10)
                        .padding(.bottom, 8)
                }
            }
            .overlay {
                if hovering {
                    PlayBadge()
                }
            }
            .overlay(alignment: .topTrailing) {
                if hovering {
                    InfoButton { showDetails = true }
                        .padding(8)
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .strokeBorder(.white.opacity(hovering ? 0.85 : 0.07), lineWidth: hovering ? 2 : 1)
            )
            .shadow(color: .black.opacity(hovering ? 0.65 : 0), radius: 22, y: 12)
            .scaleEffect(hovering ? 1.06 : 1)
            .zIndex(hovering ? 1 : 0)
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

struct LandscapeCard: View {
    let movie: Movie
    let width: CGFloat
    @Environment(\.openWindow) private var openWindow
    @State private var hovering = false
    @State private var showDetails = false

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Color.clear
                .frame(width: width, height: width * 9 / 16)
                .overlay { ArtworkView(movie: movie) }
                .overlay {
                    LinearGradient(colors: [.clear, .black.opacity(0.55)], startPoint: .center, endPoint: .bottom)
                }
                .overlay(alignment: .bottom) {
                    if movie.progress > 0 {
                        ProgressBar(value: movie.progress, height: 4)
                            .padding(.horizontal, 12)
                            .padding(.bottom, 10)
                    }
                }
                .overlay {
                    if hovering {
                        PlayBadge(size: 52)
                    }
                }
                .overlay(alignment: .topTrailing) {
                    if hovering {
                        InfoButton { showDetails = true }
                            .padding(10)
                    }
                }
                .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .strokeBorder(.white.opacity(hovering ? 0.85 : 0.07), lineWidth: hovering ? 2 : 1)
                )
                .shadow(color: .black.opacity(hovering ? 0.65 : 0), radius: 22, y: 12)
                .scaleEffect(hovering ? 1.04 : 1)

            VStack(alignment: .leading, spacing: 3) {
                Text(movie.title)
                    .font(.system(size: 14, weight: .semibold))
                    .lineLimit(1)
                Text(movie.isInProgress ? movie.remainingText : movie.metaLine)
                    .font(.system(size: 12))
                    .foregroundStyle(Theme.textSecondary)
                    .lineLimit(1)
            }
        }
        .frame(width: width, alignment: .leading)
        .zIndex(hovering ? 1 : 0)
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

struct CardInteractions: ViewModifier {
    let movie: Movie
    @Binding var hovering: Bool
    @Binding var showDetails: Bool

    func body(content: Content) -> some View {
        content
            .onHover { inside in
                withAnimation(.spring(response: 0.3, dampingFraction: 0.8)) {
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
    }
}

struct Shelf<Card: View>: View {
    let title: String
    let items: [Movie]
    let itemWidth: CGFloat
    @ViewBuilder let card: (Movie) -> Card
    @Environment(\.layout) private var layout
    @State private var position: UUID?
    @State private var hovering = false

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .font(.system(size: layout.compact ? 18 : 21, weight: .bold))
                .padding(.horizontal, layout.gutter)

            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(alignment: .top, spacing: layout.spacing) {
                    ForEach(items, id: \.uid) { movie in
                        card(movie)
                    }
                }
                .scrollTargetLayout()
                .padding(.vertical, 18)
            }
            .contentMargins(.horizontal, layout.gutter, for: .scrollContent)
            .scrollTargetBehavior(.viewAligned)
            .scrollPosition(id: $position, anchor: .leading)
            .scrollClipDisabled()
            .overlay {
                HStack(spacing: 0) {
                    if hovering && canMoveBack {
                        arrow("chevron.left", edge: .leading) { move(-1) }
                    }
                    Spacer(minLength: 0)
                    if hovering && canMoveForward {
                        arrow("chevron.right", edge: .trailing) { move(1) }
                    }
                }
                .padding(.vertical, 18)
            }
        }
        .onHover { inside in
            withAnimation(.easeOut(duration: 0.2)) { hovering = inside }
        }
    }

    private var step: Int {
        max(1, Int((layout.usable + layout.spacing) / (itemWidth + layout.spacing)))
    }

    private var currentIndex: Int {
        guard let position, let index = items.firstIndex(where: { $0.uid == position }) else { return 0 }
        return index
    }

    private var canMoveBack: Bool { currentIndex > 0 }
    private var canMoveForward: Bool { currentIndex + step < items.count }

    private func move(_ direction: Int) {
        guard !items.isEmpty else { return }
        let target = min(max(currentIndex + direction * step, 0), items.count - 1)
        withAnimation(.smooth(duration: 0.55)) {
            position = items[target].uid
        }
    }

    private func arrow(_ systemName: String, edge: Edge, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: systemName)
                .font(.system(size: 22, weight: .bold))
                .foregroundStyle(.white)
                .frame(width: max(layout.gutter, 44))
                .frame(maxHeight: .infinity)
                .background(
                    LinearGradient(
                        colors: [Theme.background.opacity(0.9), Theme.background.opacity(0)],
                        startPoint: edge == .leading ? .leading : .trailing,
                        endPoint: edge == .leading ? .trailing : .leading
                    )
                )
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(edge == .leading ? "Zurück" : "Weiter")
        .transition(.opacity)
    }
}
