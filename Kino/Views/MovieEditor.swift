import SwiftUI
import SwiftData

struct MovieEditor: View {
    @Bindable var movie: Movie
    var onDone: (() -> Void)?
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context
    @State private var yearText = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            Text("Details bearbeiten")
                .font(.system(size: 24, weight: .black))

            VStack(alignment: .leading, spacing: 14) {
                field("Titel") {
                    TextField("Titel", text: $movie.title)
                }
                HStack(spacing: 14) {
                    field("Jahr") {
                        TextField("z. B. 2019", text: $yearText)
                    }
                    VStack(alignment: .leading, spacing: 6) {
                        Text("Genre")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(Theme.textSecondary)
                        GenreMenu(selection: $movie.genre)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                VStack(alignment: .leading, spacing: 6) {
                    Text("Ablegen unter")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(Theme.textSecondary)
                    Picker("Ablegen unter", selection: kind) {
                        ForEach(MovieKind.allCases) { item in
                            Text(item.label).tag(item)
                        }
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                }
            }

            HStack {
                Spacer()
                Button("Fertig") {
                    movie.year = Int(yearText.trimmingCharacters(in: .whitespaces))
                    try? context.save()
                    if let onDone {
                        onDone()
                    } else {
                        dismiss()
                    }
                }
                .buttonStyle(PrimaryButtonStyle())
                .keyboardShortcut(.defaultAction)
            }
        }
        .padding(32)
        .frame(width: 520)
        .background(Theme.surface)
        .onAppear {
            yearText = movie.year.map { String($0) } ?? ""
        }
    }

    private func field<Field: View>(_ label: String, @ViewBuilder _ content: () -> Field) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(label)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(Theme.textSecondary)
            content()
                .textFieldStyle(.plain)
                .font(.system(size: 15))
                .padding(.horizontal, 12)
                .frame(height: 40)
                .background(Theme.surfaceHigh, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(.white.opacity(0.08)))
        }
    }

    private var kind: Binding<MovieKind> {
        Binding(
            get: { movie.kind },
            set: { movie.kind = $0 }
        )
    }
}

struct GenreMenu: View {
    @Binding var selection: String
    @State private var customMode = false
    @FocusState private var customFocused: Bool

    static let genres = [
        "Abenteuer", "Action", "Animation", "Biografie", "Dokumentation", "Drama",
        "Familie", "Fantasy", "Historie", "Horror", "Komödie", "Krimi", "Kriegsfilm",
        "Liebesfilm", "Musik", "Musical", "Mystery", "Science-Fiction", "Sport",
        "Thriller", "Western", "Feier", "Urlaub"
    ]

    var body: some View {
        if customMode {
            HStack(spacing: 8) {
                TextField("Eigenes Genre", text: $selection)
                    .textFieldStyle(.plain)
                    .font(.system(size: 15))
                    .focused($customFocused)
                    .onSubmit { customMode = false }
                Button {
                    customMode = false
                } label: {
                    Image(systemName: "checkmark")
                        .font(.system(size: 12, weight: .bold))
                }
                .buttonStyle(.plain)
                .help("Übernehmen")
            }
            .padding(.horizontal, 12)
            .frame(height: 40)
            .background(Theme.surfaceHigh, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(.white.opacity(0.25)))
            .onAppear { customFocused = true }
        } else {
            Menu {
                Button("Ohne Genre") {
                    selection = ""
                }
                Divider()
                ForEach(Self.genres, id: \.self) { genre in
                    Button {
                        selection = genre
                    } label: {
                        if selection == genre {
                            Label(genre, systemImage: "checkmark")
                        } else {
                            Text(genre)
                        }
                    }
                }
                Divider()
                Button("Eigenes Genre …") {
                    customMode = true
                }
            } label: {
                HStack {
                    Text(selection.isEmpty ? "Genre wählen" : selection)
                        .font(.system(size: 15))
                        .foregroundStyle(selection.isEmpty ? Theme.textSecondary : Theme.text)
                    Spacer(minLength: 8)
                    Image(systemName: "chevron.up.chevron.down")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(Theme.textSecondary)
                }
                .padding(.horizontal, 12)
                .frame(height: 40)
                .background(Theme.surfaceHigh, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(.white.opacity(0.08)))
                .contentShape(Rectangle())
            }
            .menuStyle(.button)
            .buttonStyle(.plain)
            .menuIndicator(.hidden)
        }
    }
}
