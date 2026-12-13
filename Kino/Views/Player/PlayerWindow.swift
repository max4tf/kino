import AppKit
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
            PlayerScreen(movie: movie)
                .navigationTitle(movie.title)
        } else {
            ContentUnavailableView("Film nicht gefunden", systemImage: "film")
                .frame(minWidth: 480, minHeight: 300)
        }
    }
}

struct PlayerScreen: View {
    let movie: Movie
    @Environment(LibraryStore.self) private var library
    @Environment(\.modelContext) private var context
    @State private var model = PlayerModel()
    @State private var showControls = true
    @State private var hideTask: Task<Void, Never>?
    @State private var scrubbing: Double?
    @State private var mountedDevices: [String] = []
    @State private var mountedPoints: [URL] = []
    @State private var lastSave = Date.distantPast
    @FocusState private var focused: Bool

    var body: some View {
        ZStack {
            Color.black

            if let view = model.videoView {
                MPVSurface(view: view)
            }

            if model.isLoading && model.errorMessage == nil {
                ProgressView()
                    .controlSize(.large)
                    .tint(.white)
            }

            if let error = model.errorMessage {
                VStack(spacing: 14) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .font(.system(size: 38))
                    Text(error)
                        .font(.system(size: 15, weight: .medium))
                        .multilineTextAlignment(.center)
                        .frame(maxWidth: 460)
                }
                .foregroundStyle(.white)
                .padding(40)
            }

            controls
                .opacity(showControls ? 1 : 0)
                .allowsHitTesting(showControls)
        }
        .ignoresSafeArea()
        .frame(minWidth: 640, minHeight: 360)
        .contentShape(Rectangle())
        .onContinuousHover { phase in
            if case .active = phase {
                revealControls()
            }
        }
        .onTapGesture(count: 2) {
            toggleFullScreen()
        }
        .onTapGesture {
            model.togglePause()
            revealControls()
        }
        .focusable()
        .focusEffectDisabled()
        .focused($focused)
        .onKeyPress(.space) {
            model.togglePause()
            revealControls()
            return .handled
        }
        .onKeyPress(.leftArrow) {
            model.seek(by: -10)
            revealControls()
            return .handled
        }
        .onKeyPress(.rightArrow) {
            model.seek(by: 10)
            revealControls()
            return .handled
        }
        .onKeyPress(.upArrow) {
            model.setVolume(model.volume + 5)
            revealControls()
            return .handled
        }
        .onKeyPress(.downArrow) {
            model.setVolume(model.volume - 5)
            revealControls()
            return .handled
        }
        .onKeyPress(characters: CharacterSet(charactersIn: "fF")) { _ in
            toggleFullScreen()
            return .handled
        }
        .animation(.easeOut(duration: 0.25), value: showControls)
        .onAppear {
            focused = true
        }
        .task {
            await start()
        }
        .onDisappear {
            stop()
        }
    }

    private var controls: some View {
        VStack(spacing: 0) {
            HStack {
                Text(movie.title)
                    .font(.system(size: 15, weight: .semibold))
                    .lineLimit(1)
                Spacer()
            }
            .padding(.leading, 86)
            .padding(.trailing, 24)
            .padding(.top, 12)
            .padding(.bottom, 40)
            .background(
                LinearGradient(colors: [.black.opacity(0.7), .clear], startPoint: .top, endPoint: .bottom)
            )

            Spacer()

            VStack(spacing: 12) {
                HStack(spacing: 12) {
                    Text(Self.format(scrubbing ?? model.position))
                        .monospacedDigit()
                        .frame(minWidth: 52, alignment: .leading)
                    Slider(
                        value: Binding(
                            get: { min(scrubbing ?? model.position, max(model.duration, 1)) },
                            set: { scrubbing = $0 }
                        ),
                        in: 0...max(model.duration, 1),
                        onEditingChanged: { editing in
                            if !editing, let target = scrubbing {
                                model.seek(to: target)
                                scrubbing = nil
                            }
                        }
                    )
                    .tint(.white)
                    Text("-" + Self.format(max(model.duration - (scrubbing ?? model.position), 0)))
                        .monospacedDigit()
                        .frame(minWidth: 58, alignment: .trailing)
                }

                HStack(spacing: 20) {
                    controlButton("gobackward.10", help: "10 Sekunden zurück") {
                        model.seek(by: -10)
                    }
                    controlButton(model.paused ? "play.fill" : "pause.fill", size: 24, help: model.paused ? "Abspielen" : "Pause") {
                        model.togglePause()
                    }
                    controlButton("goforward.10", help: "10 Sekunden vor") {
                        model.seek(by: 10)
                    }

                    Spacer()

                    HStack(spacing: 8) {
                        Image(systemName: model.volume < 1 ? "speaker.slash.fill" : "speaker.wave.2.fill")
                        Slider(
                            value: Binding(get: { model.volume }, set: { model.setVolume($0) }),
                            in: 0...100
                        )
                        .frame(width: 110)
                        .tint(.white)
                    }

                    if model.audioTracks.count > 1 {
                        Menu {
                            ForEach(model.audioTracks) { track in
                                Button {
                                    model.selectAudio(track.id)
                                } label: {
                                    if model.currentAudio == track.id {
                                        Label(track.title, systemImage: "checkmark")
                                    } else {
                                        Text(track.title)
                                    }
                                }
                            }
                        } label: {
                            Image(systemName: "waveform")
                        }
                        .menuStyle(.borderlessButton)
                        .menuIndicator(.hidden)
                        .fixedSize()
                        .help("Tonspur")
                    }

                    if !model.subtitleTracks.isEmpty {
                        Menu {
                            Button {
                                model.selectSubtitle(nil)
                            } label: {
                                if model.currentSubtitle == nil {
                                    Label("Aus", systemImage: "checkmark")
                                } else {
                                    Text("Aus")
                                }
                            }
                            Divider()
                            ForEach(model.subtitleTracks) { track in
                                Button {
                                    model.selectSubtitle(track.id)
                                } label: {
                                    if model.currentSubtitle == track.id {
                                        Label(track.title, systemImage: "checkmark")
                                    } else {
                                        Text(track.title)
                                    }
                                }
                            }
                        } label: {
                            Image(systemName: "captions.bubble")
                        }
                        .menuStyle(.borderlessButton)
                        .menuIndicator(.hidden)
                        .fixedSize()
                        .help("Untertitel")
                    }

                    controlButton("arrow.up.left.and.arrow.down.right", help: "Vollbild") {
                        toggleFullScreen()
                    }
                }
            }
            .font(.system(size: 13, weight: .medium))
            .padding(.horizontal, 28)
            .padding(.top, 48)
            .padding(.bottom, 22)
            .background(
                LinearGradient(colors: [.clear, .black.opacity(0.85)], startPoint: .top, endPoint: .bottom)
            )
        }
        .foregroundStyle(.white)
    }

    private func controlButton(_ systemName: String, size: CGFloat = 18, help: String, action: @escaping () -> Void) -> some View {
        Button {
            action()
            revealControls()
        } label: {
            Image(systemName: systemName)
                .font(.system(size: size, weight: .semibold))
                .frame(width: 36, height: 36)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(help)
        .accessibilityLabel(help)
    }

    private func revealControls() {
        showControls = true
        hideTask?.cancel()
        hideTask = Task {
            try? await Task.sleep(for: .seconds(3))
            guard !Task.isCancelled, !model.paused, scrubbing == nil else { return }
            showControls = false
            NSCursor.setHiddenUntilMouseMoves(true)
        }
    }

    private func toggleFullScreen() {
        NSApp.keyWindow?.toggleFullScreen(nil)
    }

    private func start() async {
        model.prepare()
        guard model.errorMessage == nil else { return }
        let url = library.fileURL(for: movie)
        let resume = movie.position > 5 && movie.progress < 0.95 ? movie.position : 0
        model.onPosition = { position, duration in
            save(position: position, duration: duration, force: false)
        }
        revealControls()

        guard url.pathExtension.lowercased() == "iso" else {
            model.load([url], start: resume)
            return
        }

        let attachment = await MediaImporter.attachImage(url)
        guard let mounts = attachment.mountPoints, !mounts.isEmpty else {
            let detail = attachment.error.map { " (\($0))" } ?? ""
            model.fail("Die ISO-Datei konnte nicht geöffnet werden\(detail).")
            return
        }
        mountedDevices = attachment.devices
        mountedPoints = mounts

        let titles = await Task.detached(priority: .userInitiated) {
            mounts.flatMap { MediaImporter.titleSets(in: $0) }
        }.value
        guard let main = titles.max(by: { $0.size < $1.size }) else {
            model.fail("In der ISO wurde keine Video-DVD gefunden.")
            return
        }
        let firstPart = main.vobs[0]
        let scrambled = await Task.detached(priority: .userInitiated) {
            MediaImporter.isScrambled(firstPart)
        }.value
        guard !scrambled else {
            model.fail("Diese ISO ist kopiergeschützt und kann nicht abgespielt werden.")
            return
        }
        model.load(main.vobs, start: resume)
    }

    private func stop() {
        hideTask?.cancel()
        save(position: model.position, duration: model.duration, force: true)
        model.shutdown()
        let devices = mountedDevices
        let points = mountedPoints
        if !devices.isEmpty || !points.isEmpty {
            Task.detached {
                await MediaImporter.detach(devices, mountPoints: points)
            }
        }
    }

    private func save(position: Double, duration: Double, force: Bool) {
        guard position.isFinite, position > 1 else { return }
        if !force && Date().timeIntervalSince(lastSave) < 5 { return }
        lastSave = .now
        movie.position = position
        movie.lastPlayedAt = .now
        if duration.isFinite, duration > 0, movie.duration == 0 {
            movie.duration = duration
        }
        try? context.save()
    }

    private static func format(_ seconds: Double) -> String {
        guard seconds.isFinite else { return "0:00" }
        let total = Int(seconds.rounded(.down))
        let hours = total / 3600
        let minutes = (total % 3600) / 60
        let secs = total % 60
        if hours > 0 {
            return String(format: "%d:%02d:%02d", hours, minutes, secs)
        }
        return String(format: "%d:%02d", minutes, secs)
    }
}
