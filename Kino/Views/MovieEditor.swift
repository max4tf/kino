import SwiftUI
import SwiftData

struct MovieEditor: View {
    @Bindable var movie: Movie
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context
    @State private var yearText = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Details bearbeiten")
                .font(.title2.weight(.bold))

            Form {
                TextField("Titel", text: $movie.title)
                TextField("Jahr", text: $yearText)
                TextField("Genre", text: $movie.genre)
                Picker("Ablegen unter", selection: kind) {
                    ForEach(MovieKind.allCases) { item in
                        Text(item.label).tag(item)
                    }
                }
                .pickerStyle(.segmented)
            }
            .formStyle(.grouped)

            HStack {
                Spacer()
                Button("Fertig") {
                    movie.year = Int(yearText.trimmingCharacters(in: .whitespaces))
                    try? context.save()
                    dismiss()
                }
                .keyboardShortcut(.defaultAction)
            }
        }
        .padding(24)
        .frame(width: 460)
        .onAppear {
            yearText = movie.year.map { String($0) } ?? ""
        }
    }

    private var kind: Binding<MovieKind> {
        Binding(
            get: { movie.kind },
            set: { movie.kind = $0 }
        )
    }
}
