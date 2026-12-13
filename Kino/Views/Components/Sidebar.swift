import SwiftUI
import SwiftData

struct Sidebar: View {
    @Binding var selection: SidebarItem
    @Environment(LibraryStore.self) private var library
    @Query private var movies: [Movie]

    var body: some View {
        VStack(alignment: .leading, spacing: 26) {
            group("Mediathek") {
                ForEach(SidebarItem.library) { item in
                    SidebarRow(item: item, selected: selection == item) {
                        selection = item
                    }
                }
            }

            Spacer(minLength: 0)

            VStack(alignment: .leading, spacing: 8) {
                StorageCard(count: movies.count)
                VersionLabel()
            }
        }
        .padding(.horizontal, 14)
        .padding(.top, 52)
        .padding(.bottom, 14)
        .frame(width: 232)
        .frame(maxHeight: .infinity, alignment: .top)
        .background(Theme.sidebar)
        .overlay(alignment: .top) {
            DragRegion().frame(height: 44)
        }
        .overlay(alignment: .trailing) {
            Rectangle().fill(Theme.border).frame(width: 1)
        }
    }

    private func group<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title.uppercased())
                .font(.system(size: 11, weight: .semibold))
                .tracking(0.66)
                .foregroundStyle(Theme.textSecondary)
                .padding(.horizontal, 10)
                .padding(.bottom, 8)
            content()
        }
    }
}

struct SidebarRow: View {
    let item: SidebarItem
    let selected: Bool
    var dot: Bool?
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 10) {
                Image(systemName: item.icon)
                    .font(.system(size: 15, weight: .medium))
                    .frame(width: 20)
                Text(item.title)
                    .font(.system(size: 14, weight: selected ? .semibold : .regular))
                Spacer(minLength: 0)
                if let dot {
                    Circle()
                        .fill(dot ? Theme.green : Theme.textSecondary.opacity(0.5))
                        .frame(width: 8, height: 8)
                }
            }
            .foregroundStyle(selected ? Theme.text : Theme.rowText)
            .padding(.horizontal, 10)
            .frame(height: 38)
            .background(
                selected ? Theme.selected : (hovering ? Theme.selected.opacity(0.45) : Color.clear),
                in: RoundedRectangle(cornerRadius: 8, style: .continuous)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
    }
}

struct StorageCard: View {
    let count: Int
    @Environment(LibraryStore.self) private var library

    var body: some View {
        let storage = library.storageInfo()
        Button {
            library.openFolder()
        } label: {
            VStack(alignment: .leading, spacing: 8) {
                Text("Speicher")
                    .font(.system(size: 12))
                    .foregroundStyle(Theme.textTertiary)
                ProgressBar(value: storage?.fraction ?? 0, height: 6, track: Theme.track)
                Text(detail(storage))
                    .font(.system(size: 12))
                    .foregroundStyle(Theme.textSecondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Theme.surfaceHigh, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help("Ordner der Mediathek öffnen")
    }

    private func detail(_ storage: StorageInfo?) -> String {
        let films = "\(count) \(count == 1 ? "Film" : "Filme")"
        guard let storage else { return films }
        let used = ByteCountFormatter.string(fromByteCount: storage.used, countStyle: .file)
        let total = ByteCountFormatter.string(fromByteCount: storage.total, countStyle: .file)
        return "\(used) von \(total) · \(films)"
    }
}

struct VersionLabel: View {
    @Environment(UpdateChecker.self) private var updater
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                Circle()
                    .fill(dotColor)
                    .frame(width: 6, height: 6)
                Text("Version \(updater.currentVersion)")
                    .foregroundStyle(Theme.textSecondary)
                Text("· \(status)")
                    .foregroundStyle(statusColor)
                    .lineLimit(1)
            }
            .font(.system(size: 11, weight: .medium))
            .padding(.horizontal, 12)
            .padding(.vertical, 4)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(hovering ? Theme.surfaceHigh : Color.clear, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .help(help)
    }

    private var status: String {
        switch updater.state {
        case .checking: return "wird geprüft …"
        case .downloading(let version): return "\(version) wird geladen"
        case .ready(let version): return "\(version) bereit"
        default: return updater.isUpToDate ? "aktuell" : "nicht geprüft"
        }
    }

    private var dotColor: Color {
        switch updater.state {
        case .ready, .downloading: return Theme.accent
        default: return updater.isUpToDate ? Theme.green : Theme.textSecondary
        }
    }

    private var statusColor: Color {
        if case .ready = updater.state { return Theme.accent }
        return Theme.textSecondary
    }

    private var help: String {
        if case .ready = updater.state { return "Klicken, um Kino neu zu starten und das Update zu installieren" }
        return "Klicken, um nach Updates zu suchen"
    }

    private func action() {
        if case .ready = updater.state {
            updater.installAndRelaunch()
        } else {
            Task { await updater.check(userInitiated: true) }
        }
    }
}
