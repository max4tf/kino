import Foundation
import Observation

@Observable
@MainActor
final class PlayerModel {
    struct Track: Identifiable, Hashable {
        let id: Int
        let title: String
    }

    private(set) var position: Double = 0
    private(set) var duration: Double = 0
    private(set) var paused = false
    private(set) var volume: Double = 100
    private(set) var audioTracks: [Track] = []
    private(set) var subtitleTracks: [Track] = []
    private(set) var currentAudio: Int?
    private(set) var currentSubtitle: Int?
    private(set) var errorMessage: String?
    private(set) var isLoading = true

    private(set) var videoView: MPVVideoView?
    @ObservationIgnored private(set) var controller: MPVController?

    @ObservationIgnored var onPosition: ((Double, Double) -> Void)?
    @ObservationIgnored private var startPosition: Double = 0
    @ObservationIgnored private var didSeekToStart = false

    @ObservationIgnored private var prepared = false

    func prepare() {
        guard !prepared else { return }
        prepared = true
        guard let controller = MPVController() else {
            fail("Der Player konnte nicht gestartet werden.")
            return
        }
        self.controller = controller
        videoView = MPVVideoView(controller: controller)
        controller.onEvent = { [weak self] event in
            MainActor.assumeIsolated {
                self?.handle(event)
            }
        }
    }

    func load(_ files: [URL], start: Double) {
        guard let controller, let first = files.first else { return }
        startPosition = start
        didSeekToStart = start <= 0
        let target: String
        if files.count > 1 {
            target = "edl://" + files.map { "%\($0.path.utf8.count)%\($0.path)" }.joined(separator: ";")
        } else {
            target = first.path
        }
        controller.command(["loadfile", target, "replace"])
    }

    func fail(_ message: String) {
        errorMessage = message
        isLoading = false
    }

    func togglePause() {
        controller?.command(["cycle", "pause"])
    }

    func seek(to seconds: Double) {
        controller?.command(["seek", String(format: "%.2f", max(seconds, 0)), "absolute"])
    }

    func seek(by seconds: Double) {
        controller?.command(["seek", String(format: "%.2f", seconds), "relative"])
    }

    func setVolume(_ value: Double) {
        let clamped = min(max(value, 0), 100)
        volume = clamped
        controller?.setProperty("volume", String(format: "%.0f", clamped))
    }

    func selectAudio(_ id: Int) {
        controller?.setProperty("aid", String(id))
        currentAudio = id
    }

    func selectSubtitle(_ id: Int?) {
        controller?.setProperty("sid", id.map { String($0) } ?? "no")
        currentSubtitle = id
    }

    func shutdown() {
        onPosition = nil
        videoView?.videoLayer.teardown()
        controller?.destroy()
        controller = nil
    }

    private func handle(_ event: MPVEvent) {
        switch event {
        case .double("time-pos", let value):
            position = value
            onPosition?(value, duration)
        case .double("duration", let value):
            duration = value
        case .double("volume", let value):
            volume = value
        case .flag("pause", let value):
            paused = value
        case .int("track-list/count", _):
            reloadTracks()
        case .fileLoaded:
            isLoading = false
            Task { @MainActor [weak self] in
                try? await Task.sleep(for: .seconds(3))
                guard let self, let controller = self.controller, controller.renderContext == nil else { return }
                self.fail("Die Bildausgabe konnte nicht gestartet werden (\(controller.renderError ?? "kein Grafikkontext")).")
            }
            reloadTracks()
            if !didSeekToStart {
                didSeekToStart = true
                seek(to: startPosition)
            }
        case .endFile(let error):
            if let error {
                fail("Die Datei konnte nicht abgespielt werden (\(error)).")
            }
        default:
            break
        }
    }

    private func reloadTracks() {
        guard let controller, let count = controller.string("track-list/count").flatMap({ Int($0) }) else { return }
        var audio: [Track] = []
        var subtitles: [Track] = []
        for index in 0..<count {
            let prefix = "track-list/\(index)"
            guard let id = controller.string("\(prefix)/id").flatMap({ Int($0) }) else { continue }
            let type = controller.string("\(prefix)/type")
            var parts: [String] = []
            if let title = controller.string("\(prefix)/title"), !title.isEmpty {
                parts.append(title)
            }
            if let language = controller.string("\(prefix)/lang"), !language.isEmpty {
                parts.append(Locale(identifier: "de_DE").localizedString(forLanguageCode: language) ?? language)
            }
            if let codec = controller.string("\(prefix)/codec"), !codec.isEmpty {
                parts.append(codec.uppercased())
            }
            let track = Track(id: id, title: parts.isEmpty ? "Spur \(id)" : parts.joined(separator: " · "))
            if type == "audio" {
                audio.append(track)
            } else if type == "sub" {
                subtitles.append(track)
            }
        }
        audioTracks = audio
        subtitleTracks = subtitles
        currentAudio = controller.string("aid").flatMap { Int($0) }
        currentSubtitle = controller.string("sid").flatMap { Int($0) }
    }
}
