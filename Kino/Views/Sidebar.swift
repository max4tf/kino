import SwiftUI
import SwiftData

struct Sidebar: View {
    @Binding var selection: LibrarySection?
    @Environment(LibraryStore.self) private var library
    @Query private var movies: [Movie]

    var body: some View {
        List(selection: $selection) {
            Section("Mediathek") {
                ForEach(LibrarySection.allCases) { item in
                    Label(item.title, systemImage: item.icon)
                        .tag(item)
                }
            }
            Section("Geräte") {
                HStack {
                    Label("DVD-Laufwerk", systemImage: "opticaldisc")
                    Spacer()
                    Text("bald")
                        .font(.caption2.weight(.semibold))
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(.quaternary, in: Capsule())
                }
                .foregroundStyle(.secondary)
            }
        }
        .safeAreaInset(edge: .bottom) {
            StorageBadge(count: movies.count, folder: library.folder) {
                library.openFolder()
            }
        }
    }
}

struct StorageBadge: View {
    let count: Int
    let folder: URL
    let openFolder: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("\(count) Titel in der Mediathek")
                .font(.callout.weight(.semibold))
            if let freeSpace {
                Text("\(freeSpace) frei")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Button(action: openFolder) {
                Label("Ordner öffnen", systemImage: "folder")
            }
            .buttonStyle(.link)
            .font(.caption)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .background(Color.white.opacity(0.05), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .padding(12)
    }

    private var freeSpace: String? {
        guard let bytes = try? folder
            .resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey])
            .volumeAvailableCapacityForImportantUsage
        else { return nil }
        return ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file)
    }
}
