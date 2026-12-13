import SwiftUI
import SwiftData

struct ImportView: View {
    let onBack: () -> Void
    @Environment(DVDImporter.self) private var importer
    @Environment(LibraryStore.self) private var library
    @Environment(\.modelContext) private var context
    @Environment(\.layout) private var layout

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 28) {
                header
                if layout.wideImport {
                    HStack(alignment: .top, spacing: 32) {
                        DiscCard()
                            .frame(width: 420)
                        form
                    }
                } else {
                    VStack(alignment: .leading, spacing: 24) {
                        DiscCard()
                        form
                    }
                }
            }
            .padding(.horizontal, layout.width < 700 ? 24 : 48)
            .padding(.top, 28)
            .padding(.bottom, 40)
        }
        .overlay(alignment: .top) {
            DragRegion().frame(height: 22)
        }
    }

    private var header: some View {
        HStack(spacing: 16) {
            Button(action: onBack) {
                Image(systemName: "chevron.left")
                    .font(.system(size: 14, weight: .bold))
                    .foregroundStyle(Theme.text)
                    .frame(width: 36, height: 36)
                    .background(Theme.surfaceHigh, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Zurück zur Mediathek")
            .keyboardShortcut(.cancelAction)

            Text("DVD importieren")
                .font(.system(size: 32, weight: .heavy))
                .tracking(-0.64)
                .foregroundStyle(Theme.text)
        }
    }

    private var form: some View {
        @Bindable var importer = importer
        return VStack(alignment: .leading, spacing: 22) {
            HStack(alignment: .top, spacing: 24) {
                CoverSlot()
                    .frame(width: 180)
                VStack(alignment: .leading, spacing: 16) {
                    FormField(label: "Titel") {
                        TextField("Titel", text: $importer.title)
                    }
                    HStack(spacing: 16) {
                        FormField(label: "Jahr") {
                            TextField("z. B. 2019", text: $importer.year)
                        }
                        FormField(label: "Genre") {
                            TextField("z. B. Familie", text: $importer.genre)
                        }
                    }
                    VStack(alignment: .leading, spacing: 6) {
                        Text("Ablegen unter")
                            .font(.system(size: 13))
                            .foregroundStyle(Theme.textTertiary)
                        KindPicker(selection: $importer.kind)
                    }
                }
            }
            .disabled(importer.isBusy)

            ProgressCard()

            HStack(spacing: 12) {
                Spacer()
                buttons
            }
        }
    }

    @ViewBuilder
    private var buttons: some View {
        switch importer.phase {
        case .converting, .saving:
            Button("Abbrechen") {
                importer.cancel()
            }
            .buttonStyle(DarkButtonStyle())
            Button {
                importer.ejectWhenDone.toggle()
            } label: {
                HStack(spacing: 8) {
                    if importer.ejectWhenDone {
                        Image(systemName: "checkmark")
                            .font(.system(size: 13, weight: .bold))
                    }
                    Text("DVD auswerfen, wenn fertig")
                }
            }
            .buttonStyle(PrimaryButtonStyle())
        case .finished:
            if importer.disc != nil {
                Button("DVD auswerfen") {
                    importer.eject()
                }
                .buttonStyle(DarkButtonStyle())
            }
            Button("Zur Mediathek") {
                importer.reset()
                onBack()
            }
            .buttonStyle(PrimaryButtonStyle())
        case .idle, .failed:
            Button("Abbrechen") {
                onBack()
            }
            .buttonStyle(DarkButtonStyle())
            Button(importer.errorMessage == nil ? "Import starten" : "Erneut versuchen") {
                importer.start(library: library, context: context)
            }
            .buttonStyle(PrimaryButtonStyle())
            .disabled(!importer.canStart)
            .keyboardShortcut(.defaultAction)
        }
    }
}

struct DiscCard: View {
    @Environment(DVDImporter.self) private var importer

    var body: some View {
        VStack(spacing: 24) {
            DiscGraphic(spinning: importer.phase == .converting)
                .opacity(importer.disc == nil ? 0.45 : 1)

            VStack(spacing: 6) {
                HStack(spacing: 8) {
                    Circle()
                        .fill(statusColor)
                        .frame(width: 8, height: 8)
                    Text(statusText)
                }
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(statusColor)

                Text(importer.disc?.name ?? "DVD-Laufwerk")
                    .font(.system(size: 22, weight: .bold))
                    .foregroundStyle(Theme.text)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)

                Text(importer.discDetails)
                    .font(.system(size: 14))
                    .foregroundStyle(Theme.textSecondary)
            }
            .multilineTextAlignment(.center)

            Text("Unterstützt werden DVDs ohne Kopierschutz, z. B. eigene Aufnahmen und Heimvideos. Gekaufte Film-DVDs mit Kopierschutz können nicht importiert werden.")
                .font(.system(size: 13))
                .lineSpacing(3)
                .foregroundStyle(Theme.textTertiary)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 16)
                .padding(.vertical, 14)
                .background(Theme.surfaceHigh, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        }
        .padding(32)
        .frame(maxWidth: .infinity)
        .background(Theme.surface, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .strokeBorder(Theme.border)
        )
    }

    private var statusText: String {
        if importer.disc == nil { return "Keine DVD eingelegt" }
        return importer.isProtected ? "Kopiergeschützt" : "DVD erkannt"
    }

    private var statusColor: Color {
        if importer.disc == nil { return Theme.textSecondary }
        return importer.isProtected ? Theme.danger : Theme.green
    }
}

struct DiscGraphic: View {
    let spinning: Bool
    @State private var angle: Double = 0

    var body: some View {
        ZStack {
            Circle()
                .fill(Color(hex: 0x2A2A30))
                .overlay(Circle().strokeBorder(Color(hex: 0x3A3A42)))
            Circle()
                .strokeBorder(Color(hex: 0x44444D))
                .frame(width: 200, height: 200)
            Circle()
                .strokeBorder(Color(hex: 0x44444D))
                .frame(width: 140, height: 140)
            Circle()
                .fill(Theme.surfaceHigh)
                .frame(width: 64, height: 64)
            Circle()
                .fill(Theme.background)
                .frame(width: 18, height: 18)
            Capsule()
                .fill(Color.white.opacity(spinning ? 0.12 : 0))
                .frame(width: 4, height: 60)
                .offset(y: -96)
                .rotationEffect(.degrees(angle))
        }
        .frame(width: 260, height: 260)
        .accessibilityHidden(true)
        .onChange(of: spinning, initial: true) { _, isSpinning in
            if isSpinning {
                withAnimation(.linear(duration: 1.6).repeatForever(autoreverses: false)) {
                    angle = 360
                }
            } else {
                withAnimation(.default) {
                    angle = 0
                }
            }
        }
    }
}

struct CoverSlot: View {
    @Environment(DVDImporter.self) private var importer
    @State private var hovering = false

    var body: some View {
        Button {
            importer.chooseCover()
        } label: {
            Color.clear
                .aspectRatio(2 / 3, contentMode: .fit)
                .overlay {
                    if let cover = importer.cover {
                        Image(nsImage: cover)
                            .resizable()
                            .scaledToFill()
                    } else {
                        VStack(spacing: 6) {
                            if hovering {
                                Image(systemName: "photo.badge.plus")
                                    .font(.system(size: 20))
                            }
                            Text(hovering ? "Cover wählen" : "Cover")
                                .font(.system(size: 13))
                        }
                        .foregroundStyle(Theme.textSecondary)
                    }
                }
                .background(Theme.surfaceHigh)
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .strokeBorder(Color(hex: 0x3A3A42), style: StrokeStyle(lineWidth: 1, dash: importer.cover == nil ? [4, 4] : []))
                )
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .help("Cover auswählen")
        .accessibilityLabel("Cover auswählen")
    }
}

struct FormField<Field: View>: View {
    let label: String
    @ViewBuilder let field: () -> Field

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(label)
                .font(.system(size: 13))
                .foregroundStyle(Theme.textTertiary)
            field()
                .textFieldStyle(.plain)
                .font(.system(size: 15, weight: .medium))
                .foregroundStyle(Theme.text)
                .padding(.horizontal, 14)
                .frame(height: 44)
                .background(Theme.surface, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .strokeBorder(Theme.track)
                )
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct KindPicker: View {
    @Binding var selection: MovieKind

    var body: some View {
        HStack(spacing: 3) {
            ForEach(MovieKind.allCases) { kind in
                Button {
                    selection = kind
                } label: {
                    Text(kind.label)
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(selection == kind ? Theme.text : Theme.textTertiary)
                        .frame(maxWidth: .infinity)
                        .frame(height: 38)
                        .background(selection == kind ? Theme.segment : Color.clear, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(3)
        .background(Theme.surfaceHigh, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
    }
}

struct ProgressCard: View {
    @Environment(DVDImporter.self) private var importer

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack(alignment: .firstTextBaseline) {
                Text(importer.phaseTitle)
                    .font(.system(size: 17, weight: .bold))
                    .foregroundStyle(Theme.text)
                Spacer()
                Text(importer.progressText)
                    .font(.system(size: 14))
                    .foregroundStyle(Theme.textSecondary)
            }

            ProgressBar(value: importer.progress, height: 8, track: Theme.track)
                .animation(.easeOut(duration: 0.4), value: importer.progress)

            VStack(alignment: .leading, spacing: 12) {
                StepRow(state: importer.step(0), text: "DVD eingelesen")
                StepRow(state: importer.step(1), text: "In MP4 umwandeln (H.264, 576p)")
                StepRow(state: importer.step(2), text: "In Mediathek speichern")
            }

            if importer.isProtected {
                Label("Diese DVD ist kopiergeschützt (z. B. eine gekaufte Film-DVD) und kann nicht importiert werden.", systemImage: "lock.fill")
                    .font(.system(size: 13))
                    .foregroundStyle(Theme.danger)
            } else if let message = importer.errorMessage {
                Label(message, systemImage: "exclamationmark.triangle.fill")
                    .font(.system(size: 13))
                    .foregroundStyle(Theme.danger)
            } else if importer.ffmpegURL == nil {
                Label("ffmpeg wurde nicht gefunden. Installier es mit „brew install ffmpeg“ und starte Kino neu.", systemImage: "exclamationmark.triangle.fill")
                    .font(.system(size: 13))
                    .foregroundStyle(Theme.accent)
            }
        }
        .padding(24)
        .background(Theme.surface, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .strokeBorder(Theme.border)
        )
    }
}

struct StepRow: View {
    let state: DVDImporter.StepState
    let text: String

    var body: some View {
        HStack(spacing: 12) {
            Group {
                switch state {
                case .done:
                    Image(systemName: "checkmark")
                        .font(.system(size: 13, weight: .bold))
                        .foregroundStyle(Theme.green)
                case .active:
                    Circle()
                        .fill(Theme.text)
                        .frame(width: 10, height: 10)
                case .pending:
                    Circle()
                        .strokeBorder(Color(hex: 0x636366), lineWidth: 1.5)
                        .frame(width: 10, height: 10)
                }
            }
            .frame(width: 18, height: 18)

            Text(text)
                .font(.system(size: 14, weight: state == .active ? .semibold : .regular))
                .foregroundStyle(state == .pending ? Theme.textSecondary : Theme.text)
        }
    }
}
