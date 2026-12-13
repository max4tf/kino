import SwiftUI

struct HeroView: View {
    let movie: Movie
    @Environment(\.openWindow) private var openWindow
    @State private var editing = false

    var body: some View {
        ZStack(alignment: .bottomLeading) {
            Color.clear
                .overlay { ArtworkView(movie: movie) }
                .clipped()

            LinearGradient(
                stops: [
                    .init(color: .clear, location: 0.3),
                    .init(color: Theme.background.opacity(0.7), location: 0.7),
                    .init(color: Theme.background, location: 1)
                ],
                startPoint: .top,
                endPoint: .bottom
            )

            LinearGradient(
                colors: [Theme.background.opacity(0.75), .clear],
                startPoint: .leading,
                endPoint: .center
            )

            VStack(alignment: .leading, spacing: 12) {
                Text("ZULETZT HINZUGEFÜGT")
                    .font(.caption.weight(.bold))
                    .tracking(1.6)
                    .foregroundStyle(Theme.accent)
                Text(movie.title)
                    .font(.system(size: 58, weight: .heavy))
                    .tracking(-1)
                    .lineLimit(2)
                Text(movie.metaLine)
                    .foregroundStyle(.secondary)
                HStack(spacing: 12) {
                    Button {
                        openWindow(id: "player", value: movie.uid)
                    } label: {
                        Label(movie.isInProgress ? "Weiterschauen" : "Abspielen", systemImage: "play.fill")
                    }
                    .buttonStyle(PrimaryButtonStyle())

                    Button("Details") { editing = true }
                        .buttonStyle(SecondaryButtonStyle())
                }
                .padding(.top, 6)
            }
            .frame(maxWidth: 620, alignment: .leading)
            .padding(.horizontal, 40)
            .padding(.bottom, 32)
        }
        .frame(height: 460)
        .sheet(isPresented: $editing) {
            MovieEditor(movie: movie)
        }
    }
}
