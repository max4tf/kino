import SwiftUI

struct ImportQueueView: View {
    @Environment(MediaImporter.self) private var importer

    var body: some View {
        if !importer.jobs.isEmpty {
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 10) {
                    if importer.isActive {
                        ProgressView()
                            .controlSize(.small)
                    } else {
                        Image(systemName: "checkmark.circle.fill")
                            .foregroundStyle(Theme.green)
                    }
                    Text(importer.isActive ? "Import läuft" : "Import abgeschlossen")
                        .font(.system(size: 14, weight: .bold))
                        .foregroundStyle(Theme.text)
                    Spacer()
                    if !importer.isActive {
                        Button {
                            withAnimation(.easeOut(duration: 0.2)) {
                                importer.clearFinished()
                            }
                        } label: {
                            Image(systemName: "xmark")
                                .font(.system(size: 11, weight: .bold))
                                .foregroundStyle(Theme.textTertiary)
                                .frame(width: 24, height: 24)
                                .background(Theme.surfaceHigh, in: Circle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Schließen")
                    }
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 12)

                Rectangle()
                    .fill(Theme.border)
                    .frame(height: 1)

                ScrollView {
                    VStack(alignment: .leading, spacing: 14) {
                        ForEach(importer.jobs) { job in
                            ImportJobRow(job: job)
                        }
                    }
                    .padding(16)
                }
                .frame(maxHeight: 360)
                .fixedSize(horizontal: false, vertical: true)
            }
            .frame(width: 400)
            .background(Theme.surface, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .strokeBorder(Theme.border)
            )
            .shadow(color: .black.opacity(0.45), radius: 24, y: 10)
            .padding(20)
            .transition(.move(edge: .bottom).combined(with: .opacity))
        }
    }
}

struct ImportJobRow: View {
    let job: ImportJob
    @Environment(MediaImporter.self) private var importer

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack(spacing: 8) {
                Image(systemName: icon)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(iconColor)
                    .frame(width: 16)
                Text(job.name)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Theme.text)
                    .lineLimit(1)
                    .truncationMode(.middle)
                Spacer(minLength: 8)
                if job.isOpen {
                    Button {
                        importer.cancel(job)
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .foregroundStyle(Theme.textSecondary)
                    }
                    .buttonStyle(.plain)
                    .help("Abbrechen")
                    .accessibilityLabel("Import abbrechen")
                }
            }

            if job.state == .copying {
                ProgressBar(value: job.progress, height: 4, track: Theme.track)
                    .animation(.easeOut(duration: 0.3), value: job.progress)
            } else if job.state == .checking {
                ProgressView()
                    .progressViewStyle(.linear)
                    .tint(Theme.text)
            }

            Text(status)
                .font(.system(size: 12))
                .foregroundStyle(statusColor)
                .lineLimit(3)
                .textSelection(.enabled)

            if let note = job.note {
                Text(note)
                    .font(.system(size: 12))
                    .foregroundStyle(Theme.accent)
                    .fixedSize(horizontal: false, vertical: true)
                    .textSelection(.enabled)
            }
        }
    }

    private var icon: String {
        switch job.state {
        case .waiting: "clock"
        case .checking: "magnifyingglass"
        case .copying: "doc.on.doc"
        case .finished: "checkmark"
        case .failed: "exclamationmark.triangle.fill"
        case .cancelled: "minus.circle"
        }
    }

    private var iconColor: Color {
        switch job.state {
        case .finished: Theme.green
        case .failed: Theme.danger
        default: Theme.textTertiary
        }
    }

    private var status: String {
        switch job.state {
        case .waiting:
            return "Wartet …"
        case .checking:
            return job.isDiscImage ? "DVD wird gelesen …" : "Wird geprüft …"
        case .copying:
            let percent = Int((job.progress * 100).rounded())
            if let remaining = job.remaining, remaining > 5 {
                let minutes = max(1, Int((remaining / 60).rounded()))
                return "\(job.isDiscImage ? "Film wird übernommen" : "Wird kopiert") · \(percent) % · noch ca. \(minutes) Min."
            }
            return "\(job.isDiscImage ? "Film wird übernommen" : "Wird kopiert") · \(percent) %"
        case .finished:
            return "In der Mediathek"
        case .failed(let message):
            return message
        case .cancelled:
            return "Abgebrochen"
        }
    }

    private var statusColor: Color {
        if case .failed = job.state { return Theme.danger }
        return Theme.textSecondary
    }
}
