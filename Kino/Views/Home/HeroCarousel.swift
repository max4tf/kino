import SwiftUI

struct HeroCarousel: View {
    let movies: [Movie]
    @Environment(\.layout) private var layout
    @Environment(\.openWindow) private var openWindow
    @State private var index = 0
    @State private var paused = false
    @State private var detailMovie: Movie?

    private var current: Movie {
        movies[min(index, movies.count - 1)]
    }

    var body: some View {
        ZStack(alignment: .bottomLeading) {
            ZStack {
                ForEach(Array(movies.enumerated()), id: \.element.uid) { offset, movie in
                    Color.clear
                        .overlay { ArtworkView(movie: movie) }
                        .clipped()
                        .opacity(offset == index ? 1 : 0)
                        .scaleEffect(offset == index ? 1 : 1.06)
                }
            }

            LinearGradient(
                stops: [
                    .init(color: Theme.background.opacity(0), location: 0.4),
                    .init(color: Theme.background.opacity(0.82), location: 0.8),
                    .init(color: Theme.background, location: 1)
                ],
                startPoint: .top,
                endPoint: .bottom
            )
            LinearGradient(
                colors: [Theme.background.opacity(0.9), Theme.background.opacity(0)],
                startPoint: .leading,
                endPoint: UnitPoint(x: 0.7, y: 0.5)
            )

            info
                .id(current.uid)
                .transition(.opacity.combined(with: .offset(y: 14)))
                .padding(.leading, layout.gutter)
                .padding(.bottom, 120)

            if movies.count > 1 {
                dots
                    .frame(maxWidth: .infinity, alignment: .trailing)
                    .padding(.trailing, layout.gutter)
                    .padding(.bottom, 132)
            }
        }
        .frame(height: layout.heroHeight)
        .clipped()
        .onHover { paused = $0 }
        .task(id: movies.map(\.uid)) {
            index = 0
            guard movies.count > 1 else { return }
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(9))
                if Task.isCancelled { break }
                if !paused {
                    withAnimation(.easeInOut(duration: 0.9)) {
                        index = (index + 1) % movies.count
                    }
                }
            }
        }
        .sheet(item: $detailMovie) { movie in
            MovieDetailSheet(movie: movie)
        }
    }

    private var info: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 8) {
                Image("Logo")
                    .resizable()
                    .scaledToFit()
                    .frame(width: 16, height: 16)
                Text(current.kind == .home ? "HEIMVIDEO" : "FILM")
                    .font(.system(size: 12, weight: .heavy))
                    .tracking(2.6)
                    .foregroundStyle(.white.opacity(0.75))
            }

            Text(current.title)
                .font(.system(size: layout.heroTitleSize, weight: .black))
                .tracking(-1.2)
                .lineLimit(2)
                .minimumScaleFactor(0.6)
                .shadow(color: .black.opacity(0.4), radius: 12, y: 4)

            MetaRow(movie: current)

            if current.isInProgress {
                HStack(spacing: 12) {
                    ProgressBar(value: current.progress)
                        .frame(width: 180)
                    Text(current.remainingText)
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(Theme.textSecondary)
                }
            }

            HStack(spacing: 12) {
                Button {
                    openWindow(id: "player", value: current.uid)
                } label: {
                    Label(current.isInProgress ? "Weiterschauen" : "Abspielen", systemImage: "play.fill")
                }
                .buttonStyle(PrimaryButtonStyle())

                Button {
                    detailMovie = current
                } label: {
                    Label("Mehr Infos", systemImage: "info.circle")
                }
                .buttonStyle(SecondaryButtonStyle())
            }
            .padding(.top, 6)
        }
        .frame(maxWidth: min(layout.width * 0.58, 660), alignment: .leading)
    }

    private var dots: some View {
        HStack(spacing: 6) {
            ForEach(movies.indices, id: \.self) { position in
                Capsule()
                    .fill(position == index ? Theme.accent : Color.white.opacity(0.35))
                    .frame(width: position == index ? 24 : 8, height: 4)
                    .contentShape(Rectangle().inset(by: -6))
                    .onTapGesture {
                        withAnimation(.easeInOut(duration: 0.6)) { index = position }
                    }
            }
        }
        .accessibilityHidden(true)
    }
}
