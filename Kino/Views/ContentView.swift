import SwiftUI
import SwiftData
import UniformTypeIdentifiers

struct ContentView: View {
    @Environment(LibraryStore.self) private var library
    @Environment(UpdateChecker.self) private var updater
    @Environment(\.modelContext) private var context
    @State private var section: LibrarySection = .home
    @State private var search = ""
    @State private var scrollOffset: CGFloat = 0
    @State private var isDropTargeted = false

    var body: some View {
        GeometryReader { geometry in
            ZStack(alignment: .top) {
                Theme.background

                page

                TopBar(
                    section: $section,
                    search: $search,
                    solid: scrollOffset > 24,
                    onAdd: addFiles,
                    onRefresh: refresh
                )
            }
            .environment(\.layout, LayoutMetrics(width: geometry.size.width))
        }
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
        .onChange(of: section) { _, _ in
            scrollOffset = 0
        }
        .onChange(of: library.requestImport) { _, requested in
            guard requested else { return }
            library.requestImport = false
            addFiles()
        }
    }

    @ViewBuilder
    private var page: some View {
        if !search.isEmpty {
            LibraryGridPage(section: nil, search: search, offset: $scrollOffset)
                .id("search")
        } else if section == .home {
            HomePage(offset: $scrollOffset)
                .id(LibrarySection.home)
        } else {
            LibraryGridPage(section: section, search: "", offset: $scrollOffset)
                .id(section)
        }
    }

    private func refresh() {
        Task { await library.scan(context: context) }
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
            Theme.background.opacity(0.82)
            VStack(spacing: 14) {
                Image(systemName: "arrow.down.to.line")
                    .font(.system(size: 40, weight: .bold))
                    .foregroundStyle(Theme.accent)
                Text("Loslassen zum Hinzufügen")
                    .font(.system(size: 26, weight: .black))
                Text("MP4, M4V und MOV")
                    .foregroundStyle(Theme.textSecondary)
            }
        }
        .overlay {
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .strokeBorder(style: StrokeStyle(lineWidth: 2, dash: [10, 8]))
                .foregroundStyle(Theme.accent.opacity(0.8))
                .padding(18)
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
    }
}
