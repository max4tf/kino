import SwiftUI

struct TopBar: View {
    @Binding var section: LibrarySection
    @Binding var search: String
    let solid: Bool
    let onAdd: () -> Void
    let onRefresh: () -> Void
    @Environment(\.layout) private var layout
    @Environment(LibraryStore.self) private var library

    var body: some View {
        HStack(spacing: layout.compact ? 14 : 30) {
            BrandMark(compact: layout.compact)

            if layout.compact {
                Menu {
                    Picker("Bereich", selection: $section) {
                        ForEach(LibrarySection.allCases) { item in
                            Text(item.title).tag(item)
                        }
                    }
                    .pickerStyle(.inline)
                } label: {
                    Text(section.title)
                        .font(.system(size: 14, weight: .bold))
                }
                .menuStyle(.borderlessButton)
                .fixedSize()
            } else {
                HStack(spacing: 24) {
                    ForEach(LibrarySection.allCases) { item in
                        TabButton(title: item.title, selected: item == section && search.isEmpty) {
                            search = ""
                            section = item
                        }
                    }
                }
            }

            Spacer(minLength: 12)

            if library.isScanning {
                ProgressView()
                    .controlSize(.small)
            }

            SearchField(text: $search, width: layout.compact ? 150 : 250)

            CircleIconButton(systemName: "arrow.clockwise", help: "Mediathek aktualisieren", action: onRefresh)
            CircleIconButton(systemName: "plus", help: "Filme hinzufügen (⌘O)", action: onAdd)
        }
        .padding(.leading, 86)
        .padding(.trailing, layout.gutter)
        .frame(height: 68)
        .background {
            ZStack {
                LinearGradient(colors: [.black.opacity(0.8), .black.opacity(0)], startPoint: .top, endPoint: .bottom)
                    .opacity(solid ? 0 : 1)
                Rectangle()
                    .fill(.ultraThinMaterial)
                    .overlay(Theme.background.opacity(0.78))
                    .overlay(alignment: .bottom) {
                        Rectangle().fill(.white.opacity(0.06)).frame(height: 1)
                    }
                    .opacity(solid ? 1 : 0)
                DragRegion()
            }
        }
        .animation(.easeOut(duration: 0.25), value: solid)
    }
}

struct TabButton: View {
    let title: String
    let selected: Bool
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            VStack(spacing: 6) {
                Text(title)
                    .font(.system(size: 14, weight: selected ? .bold : .medium))
                    .foregroundStyle(selected ? Color.white : Color.white.opacity(hovering ? 0.92 : 0.62))
                Capsule()
                    .fill(selected ? Theme.accent : Color.clear)
                    .frame(width: 18, height: 3)
            }
            .padding(.top, 9)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .animation(.easeOut(duration: 0.15), value: selected)
    }
}

struct SearchField: View {
    @Binding var text: String
    let width: CGFloat
    @FocusState private var focused: Bool

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(.white.opacity(0.7))
            TextField("Titel oder Genre suchen", text: $text)
                .textFieldStyle(.plain)
                .font(.system(size: 13))
                .focused($focused)
            if !text.isEmpty {
                Button {
                    text = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(.white.opacity(0.6))
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Suche leeren")
            }
        }
        .padding(.horizontal, 12)
        .frame(width: width, height: 34)
        .background(Color.white.opacity(focused ? 0.14 : 0.08), in: Capsule())
        .overlay(Capsule().strokeBorder(.white.opacity(focused ? 0.35 : 0.08)))
        .animation(.easeOut(duration: 0.15), value: focused)
    }
}

struct CircleIconButton: View {
    let systemName: String
    let help: String
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            Image(systemName: systemName)
                .font(.system(size: 13, weight: .bold))
                .foregroundStyle(.white)
                .frame(width: 34, height: 34)
                .background(Color.white.opacity(hovering ? 0.18 : 0.08), in: Circle())
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .help(help)
        .accessibilityLabel(help)
    }
}
