import SwiftUI
import SwiftData
import UniformTypeIdentifiers

struct ContentView: View {
    @Environment(LibraryStore.self) private var library
    @Environment(UpdateChecker.self) private var updater
    @Environment(\.modelContext) private var context
    @State private var selection: SidebarItem = .home
    @State private var search = ""
    @State private var isDropTargeted = false

    var body: some View {
        HStack(spacing: 0) {
            Sidebar(selection: $selection)
            GeometryReader { geometry in
                page
                    .frame(width: geometry.size.width, height: geometry.size.height)
                    .environment(\.layout, LayoutMetrics(width: geometry.size.width))
            }
        }
        .background(Theme.background)
        .ignoresSafeArea()
        .background(WindowConfigurator())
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
        .onChange(of: selection) { _, _ in
            search = ""
        }
        .onChange(of: library.requestImport) { _, requested in
            guard requested else { return }
            library.requestImport = false
            addFiles()
        }
        .onChange(of: library.requestDVDImport) { _, requested in
            guard requested else { return }
            library.requestDVDImport = false
            selection = .dvd
        }
    }

    @ViewBuilder
    private var page: some View {
        if selection == .dvd {
            ImportView { selection = .home }
        } else if !search.isEmpty {
            LibraryGridPage(item: nil, search: $search, onImport: openImport)
                .id("search")
        } else if selection == .home {
            HomePage(search: $search, onImport: openImport)
        } else {
            LibraryGridPage(item: selection, search: $search, onImport: openImport)
                .id(selection)
        }
    }

    private func openImport() {
        selection = .dvd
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
            Theme.background.opacity(0.85)
            VStack(spacing: 12) {
                Image(systemName: "square.and.arrow.down")
                    .font(.system(size: 40, weight: .semibold))
                Text("Loslassen, um Filme hinzuzufügen")
                    .font(.system(size: 22, weight: .bold))
                Text("MP4, M4V und MOV")
                    .foregroundStyle(Theme.textSecondary)
            }
            .foregroundStyle(Theme.text)
        }
        .overlay {
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .strokeBorder(style: StrokeStyle(lineWidth: 2, dash: [8, 6]))
                .foregroundStyle(Color.white.opacity(0.5))
                .padding(16)
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
    }
}
