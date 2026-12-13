import AVKit
import SwiftUI
import SwiftData

struct PlayerWindow: View {
    let movieID: UUID?
    @Query private var movies: [Movie]

    init(movieID: UUID?) {
        self.movieID = movieID
        let id = movieID ?? UUID()
        _movies = Query(filter: #Predicate<Movie> { $0.uid == id })
    }

    var body: some View {
        if let movie = movies.first {
            PlayerView(movie: movie)
                .navigationTitle(movie.title)
        } else {
            ContentUnavailableView("Film nicht gefunden", systemImage: "film")
                .frame(minWidth: 480, minHeight: 300)
        }
    }
}

struct PlayerView: View {
    let movie: Movie
    @Environment(LibraryStore.self) private var library
    @Environment(\.modelContext) private var context
    @State private var player: AVPlayer?
    @State private var observer: Any?

    var body: some View {
        ZStack {
            Color.black
            if let player {
                PlayerSurface(player: player)
            }
        }
        .ignoresSafeArea()
        .frame(minWidth: 640, minHeight: 360)
        .onAppear(perform: start)
        .onDisappear(perform: stop)
    }

    private func start() {
        guard player == nil else { return }
        let newPlayer = AVPlayer(url: library.fileURL(for: movie))
        if movie.position > 5 && movie.progress < 0.95 {
            newPlayer.seek(to: CMTime(seconds: movie.position, preferredTimescale: 600))
        }
        observer = newPlayer.addPeriodicTimeObserver(
            forInterval: CMTime(seconds: 5, preferredTimescale: 600),
            queue: .main
        ) { time in
            MainActor.assumeIsolated {
                save(time.seconds)
            }
        }
        player = newPlayer
        newPlayer.play()
    }

    private func stop() {
        guard let player else { return }
        save(player.currentTime().seconds)
        if let observer {
            player.removeTimeObserver(observer)
        }
        player.pause()
        observer = nil
        self.player = nil
    }

    private func save(_ seconds: Double) {
        guard seconds.isFinite, seconds > 0 else { return }
        movie.position = seconds
        movie.lastPlayedAt = .now
        if movie.duration == 0, let duration = player?.currentItem?.duration.seconds, duration.isFinite {
            movie.duration = duration
        }
        try? context.save()
    }
}

struct PlayerSurface: NSViewRepresentable {
    let player: AVPlayer

    func makeNSView(context: Context) -> AVPlayerView {
        let view = AVPlayerView()
        view.player = player
        view.controlsStyle = .floating
        view.allowsPictureInPicturePlayback = true
        view.showsFullScreenToggleButton = true
        return view
    }

    func updateNSView(_ view: AVPlayerView, context: Context) {
        if view.player !== player {
            view.player = player
        }
    }
}
