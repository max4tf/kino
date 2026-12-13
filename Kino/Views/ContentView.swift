import SwiftUI
import SwiftData
import UniformTypeIdentifiers

struct ContentView: View {
    @Environment(LibraryStore.self) private var library
    @Environment(UpdateChecker.self) private var updater
    @Environment(\.modelContext) private var context
    @State private var section: LibrarySection? = .home
    @State private var search = ""
    @State private var isDropTargeted = false

    var body: some View {
        NavigationSplitView {
            Sidebar(selection: $section)
                .navigationSplitViewColumnWidth(min: 200, ideal: 230, max: 280)
        } detail: {
            detail
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(Theme.background)
        }
        .searchable(text: $search, placement: .toolbar, prompt: "Filme durchsuchen")
        .toolbar {
            ToolbarItemGroup {
                if library.isScanning {
                    ProgressView().controlSize(.small)
                }
                Button {
                    Task { await library.scan(context: context) }
                } label: {
                    Label("Aktualisieren", systemImage: "arrow.clockwise")
                }
                Button {
                    addFiles()
                } label: {
                    Label("Filme hinzufügen", systemImage: "plus")
                }
            }
        }
        .onDrop(of: [UTType.fileURL], isTargeted: $isDropTargeted) { providers in
            handleDrop(providers)
            return true
        }
        .overlay {
            if isDropTargeted {
                DropOverlay()
            }
        }
        .overlay(alignment: .bottomTrailing) {
            UpdateBanner()
                .animation(.spring(duration: 0.35), value: updater.state)
        }
        .alert(
            "Updates",
            isPresented: Binding(
                get: { updater.message != nil },
                set: { if !$0 { updater.dismissMessage() } }
            )
        ) {
            Button("OK", role: .cancel) { updater.dismissMessage() }
        } message: {
            Text(updater.message ?? "")
        }
        .task {
            await library.scan(context: context)
        }
        .task {
            await updater.checkOnLaunch()
        }
        .onChange(of: library.requestImport) { _, requested in
            guard requested else { return }
            library.requestImport = false
            addFiles()
        }
    }

    @ViewBuilder
    private var detail: some View {
        if !search.isEmpty {
            MovieGridView(section: nil, search: search)
        } else {
            switch section ?? .home {
            case .home:
                HomeView()
            case let other:
                MovieGridView(section: other, search: "")
            }
        }
    }

    private func addFiles() {
        let urls = library.chooseFiles()
        guard !urls.isEmpty else { return }
        Task { await library.importFiles(urls, context: context) }
    }

    private func handleDrop(_ providers: [NSItemProvider]) {
        Task {
            var urls: [URL] = []
            for provider in providers {
                if let url = await provider.loadFileURL() {
                    urls.append(url)
                }
            }
            await library.importFiles(urls, context: context)
        }
    }
}

struct DropOverlay: View {
    var body: some View {
        ZStack {
            Color.black.opacity(0.6)
            VStack(spacing: 12) {
                Image(systemName: "square.and.arrow.down")
                    .font(.system(size: 44, weight: .semibold))
                Text("Loslassen, um Filme hinzuzufügen")
                    .font(.title3.weight(.semibold))
                Text("MP4, M4V und MOV")
                    .foregroundStyle(.secondary)
            }
        }
        .overlay {
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .strokeBorder(style: StrokeStyle(lineWidth: 2, dash: [8, 6]))
                .foregroundStyle(.white.opacity(0.6))
                .padding(16)
        }
        .allowsHitTesting(false)
    }
}
