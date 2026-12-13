import SwiftUI

struct UpdateBanner: View {
    @Environment(UpdateChecker.self) private var updater

    var body: some View {
        switch updater.state {
        case .downloading(let version):
            content {
                ProgressView().controlSize(.small)
                Text("Kino \(version) wird geladen …")
            }
        case .ready(let version):
            content {
                Image(systemName: "arrow.down.circle.fill")
                    .foregroundStyle(Theme.accent)
                Text("Kino \(version) ist bereit")
                Button("Neu starten") {
                    updater.installAndRelaunch()
                }
                .buttonStyle(.borderedProminent)
                .tint(Theme.accent)
                .controlSize(.small)
            }
        default:
            EmptyView()
        }
    }

    private func content<Inner: View>(@ViewBuilder _ inner: () -> Inner) -> some View {
        HStack(spacing: 10) {
            inner()
        }
        .font(.callout.weight(.medium))
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .background(.regularMaterial, in: Capsule())
        .shadow(color: .black.opacity(0.35), radius: 14, y: 6)
        .padding(20)
        .transition(.move(edge: .bottom).combined(with: .opacity))
    }
}
