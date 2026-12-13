import SwiftUI
import SwiftData

@main
struct KinoApp: App {
    @State private var library = LibraryStore()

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
                .frame(minWidth: 1100, minHeight: 720)
                .preferredColorScheme(.dark)
        }
        .modelContainer(container)
        .commands {
            CommandGroup(after: .newItem) {
                Button("Filme hinzufügen …") {
                    library.requestImport = true
                }
                .keyboardShortcut("o")
            }
        }

        WindowGroup("Player", id: "player", for: UUID.self) { $movieID in
            PlayerWindow(movieID: movieID)
                .environment(library)
                .preferredColorScheme(.dark)
        }
        .modelContainer(container)
        .windowStyle(.hiddenTitleBar)
        .defaultSize(width: 1280, height: 720)
    }
}
