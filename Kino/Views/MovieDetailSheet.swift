import SwiftUI

struct MovieDetailSheet: View {
    @Bindable var movie: Movie
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openWindow) private var openWindow
    @Environment(LibraryStore.self) private var library
    @State private var editing = false

    var body: some View {
        Group {
            if editing {
                MovieEditor(movie: movie) {
                    editing = false
                }
            } else {
                details
            }
        }
        .background(Theme.surface)
        .preferredColorScheme(.dark)
    }

    private var details: some View {
        VStack(alignment: .leading, spacing: 0) {
            ZStack(alignment: .bottomLeading) {
                Color.clear
                    .frame(height: 320)
                    .overlay { ArtworkView(movie: movie) }
                    .clipped()
                LinearGradient(
                    stops: [
                        .init(color: Theme.surface.opacity(0), location: 0.35),
                        .init(color: Theme.surface, location: 1)
                    ],
                    startPoint: .top,
                    endPoint: .bottom
                )
                VStack(alignment: .leading, spacing: 10) {
                    Text(movie.title)
                        .font(.system(size: 38, weight: .black))
                        .tracking(-0.8)
                        .lineLimit(2)
                    MetaRow(movie: movie)
                }
                .padding(.horizontal, 32)
                .padding(.bottom, 8)
            }

            VStack(alignment: .leading, spacing: 22) {
                if movie.isInProgress {
                    HStack(spacing: 12) {
                        ProgressBar(value: movie.progress)
                            .frame(width: 220)
                        Text(movie.remainingText)
                            .font(.system(size: 13, weight: .medium))
                            .foregroundStyle(Theme.textSecondary)
                    }
                }

                HStack(spacing: 10) {
                    Button {
                        openWindow(id: "player", value: movie.uid)
                        dismiss()
                    } label: {
                        Label(movie.isInProgress ? "Weiterschauen" : "Abspielen", systemImage: "play.fill")
                    }
                    .buttonStyle(PrimaryButtonStyle())

                    if movie.position > 0 {
                        Button {
                            movie.position = 0
                            openWindow(id: "player", value: movie.uid)
                            dismiss()
                        } label: {
                            Label("Von vorne", systemImage: "arrow.counterclockwise")
                        }
                        .buttonStyle(SecondaryButtonStyle())
                    }

                    Spacer()

                    CircleIconButton(systemName: "pencil", help: "Bearbeiten") {
                        editing = true
                    }
                    CircleIconButton(systemName: "folder", help: "Im Finder zeigen") {
                        library.reveal(movie)
                    }
                }

                VStack(alignment: .leading, spacing: 6) {
                    detailLine("Abgelegt unter", movie.kind.label)
                    detailLine("Hinzugefügt", movie.addedAt.formatted(date: .long, time: .omitted))
                    detailLine("Datei", movie.fileName)
                }
            }
            .padding(32)
        }
        .frame(width: 680)
        .overlay(alignment: .topTrailing) {
            CircleIconButton(systemName: "xmark", help: "Schließen") {
                dismiss()
            }
            .keyboardShortcut(.cancelAction)
            .padding(16)
        }
    }

    private func detailLine(_ label: String, _ value: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Text(label)
                .foregroundStyle(.white.opacity(0.45))
                .frame(width: 120, alignment: .leading)
            Text(value)
                .foregroundStyle(.white.opacity(0.85))
                .lineLimit(1)
                .truncationMode(.middle)
        }
        .font(.system(size: 13))
    }
}
