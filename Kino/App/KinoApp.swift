import AppKit
import SwiftUI
import SwiftData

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
