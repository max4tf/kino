import AppKit
import SwiftUI
import SwiftData

final class SelfTestResult: @unchecked Sendable {
    var success = false
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationWillTerminate(_ notification: Notification) {
        MainActor.assumeIsolated {
            UpdateChecker.shared.installOnQuitIfReady()
        }
    }
}

@main
struct KinoApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @State private var library = LibraryStore()
    @State private var importer = MediaImporter()
    private let updater = UpdateChecker.shared

    init() {
        signal(SIGPIPE, SIG_IGN)
        let arguments = CommandLine.arguments
        if let index = arguments.firstIndex(of: "--selftest") {
            let file = arguments.indices.contains(index + 1) ? arguments[index + 1] : ""
            exit(MPVController.selfTest(file: file) ? 0 : 1)
        }
        if let index = arguments.firstIndex(of: "--selftest-window") {
            let file = arguments.indices.contains(index + 1) ? arguments[index + 1] : ""
            exit(WindowSelfTest.run(file: file) ? 0 : 1)
        }
        if let index = arguments.firstIndex(of: "--selftest-render") {
            let file = arguments.indices.contains(index + 1) ? arguments[index + 1] : ""
            exit(RenderSelfTest.run(file: file) ? 0 : 1)
        }
        if let index = arguments.firstIndex(of: "--selftest-iso") {
            let file = arguments.indices.contains(index + 1) ? arguments[index + 1] : ""
            exit(Self.isoSelfTest(URL(fileURLWithPath: file)) ? 0 : 1)
        }
    }

    private static func isoSelfTest(_ url: URL) -> Bool {
        let semaphore = DispatchSemaphore(value: 0)
        let box = SelfTestResult()
        Task.detached {
            defer { semaphore.signal() }
            guard let ffmpeg = MediaProbe.ffmpegURL else {
                print("ISO-Test: ffmpeg fehlt")
                return
            }
            let attachment = await MediaImporter.attachImage(url)
            guard let mounts = attachment.mountPoints,
                  let videoTS = mounts.compactMap({ DVDStructure.videoTSFolder(in: $0) }).first
            else {
                print("ISO-Test: Einbinden fehlgeschlagen \(attachment.error ?? "")")
                return
            }
            let all = DVDStructure.titles(in: videoTS)
            let chosen = DVDStructure.selectTitles(all)
            print("ISO-Test: \(all.count) Titel, \(chosen.count) ausgewählt: \(chosen.map { String(format: "%.0f s", $0.duration) })")
            var allGood = !chosen.isEmpty
            for (index, title) in chosen.enumerated() {
                let output = FileManager.default.temporaryDirectory.appendingPathComponent("kino-selftest-\(index).mkv")
                let result = DVDStructure.extract(title, videoTS: videoTS, ffmpeg: ffmpeg, output: output, cancel: CancelFlag()) { _ in }
                let info = await MediaImporter.capture(ffmpeg, ["-hide_banner", "-nostdin", "-i", output.path])
                let duration = MediaImporter.parseDuration(info) ?? 0
                let plays = result.success && MPVController.selfTest(file: output.path)
                let durationMatches = abs(duration - title.duration) < 5
                print("ISO-Test: Titel \(index + 1) erwartet \(Int(title.duration)) s, Datei \(Int(duration)) s, abspielbar \(plays), Fehler \(result.error ?? "-")")
                allGood = allGood && plays && durationMatches
            }
            box.success = allGood
            await MediaImporter.detach(attachment.devices, mountPoints: mounts)
        }
        semaphore.wait()
        return box.success
    }

    let container: ModelContainer = {
        do {
            return try ModelContainer(for: Movie.self)
        } catch {
            fatalError("Datenbank konnte nicht geöffnet werden: \(error)")
        }
    }()

    var body: some Scene {
        WindowGroup("Kino") {
            ContentView()
                .environment(library)
                .environment(updater)
                .environment(importer)
                .frame(minWidth: 900, minHeight: 600)
                .preferredColorScheme(.dark)
        }
        .modelContainer(container)
        .windowStyle(.hiddenTitleBar)
        .defaultSize(width: 1440, height: 900)
        .commands {
            CommandGroup(after: .appInfo) {
                Button("Nach Updates suchen …") {
                    Task { await updater.check(userInitiated: true) }
                }
            }
            CommandGroup(after: .newItem) {
                Button("Importieren …") {
                    library.requestImport = true
                }
                .keyboardShortcut("o")
            }
        }

        WindowGroup("Player", id: "player", for: UUID.self) { $movieID in
            PlayerWindow(movieID: movieID)
                .environment(library)
                .environment(updater)
                .environment(importer)
                .preferredColorScheme(.dark)
        }
        .modelContainer(container)
        .windowStyle(.hiddenTitleBar)
        .defaultSize(width: 1280, height: 720)
    }
}
