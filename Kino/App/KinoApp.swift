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
        let arguments = CommandLine.arguments
        if let index = arguments.firstIndex(of: "--selftest") {
            let file = arguments.indices.contains(index + 1) ? arguments[index + 1] : ""
            exit(MPVController.selfTest(file: file) ? 0 : 1)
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
            if let problem = await MediaImporter.checkDiscImage(url) {
                print("ISO-Test: \(problem)")
                return
            }
            let attachment = await MediaImporter.attachImage(url)
            guard let mounts = attachment.mountPoints else {
                print("ISO-Test: Einbinden fehlgeschlagen \(attachment.error ?? "")")
                return
            }
            let titles = mounts.flatMap { MediaImporter.titleSets(in: $0) }
            print("ISO-Test: \(titles.count) Titel gefunden")
            if let main = titles.max(by: { $0.size < $1.size }) {
                let target = main.vobs.count > 1
                    ? "edl://" + main.vobs.map { "%\($0.path.utf8.count)%\($0.path)" }.joined(separator: ";")
                    : main.vobs[0].path
                box.success = MPVController.selfTest(file: target)
            }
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
