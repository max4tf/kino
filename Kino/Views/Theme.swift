import AppKit
import SwiftUI

extension Color {
    init(hex: UInt32, opacity: Double = 1) {
        self.init(
            .sRGB,
            red: Double((hex >> 16) & 0xFF) / 255,
            green: Double((hex >> 8) & 0xFF) / 255,
            blue: Double(hex & 0xFF) / 255,
            opacity: opacity
        )
    }
}

enum Theme {
    static let background = Color(hex: 0x09090B)
    static let surface = Color(hex: 0x141418)
    static let surfaceHigh = Color(hex: 0x1E1E24)
    static let accent = Color(hex: 0xF50D0D)
    static let textSecondary = Color.white.opacity(0.62)
    static let backgroundNS = NSColor(red: 0.035, green: 0.035, blue: 0.043, alpha: 1)

    static func tint(for seed: String) -> Color {
        let value = seed.unicodeScalars.reduce(UInt32(7)) { ($0 &* 31) &+ $1.value }
        let hue = Double(value % 360) / 360
        return Color(hue: hue, saturation: 0.5, brightness: 0.34)
    }
}

struct LayoutMetrics: Equatable {
    var width: CGFloat = 1280

    var compact: Bool { width < 860 }
    var gutter: CGFloat { width < 860 ? 24 : (width < 1500 ? 48 : 64) }
    var spacing: CGFloat { width < 860 ? 10 : 14 }
    var usable: CGFloat { max(width - gutter * 2, 280) }

    var posterWidth: CGFloat { itemWidth(target: 190) }
    var landscapeWidth: CGFloat { itemWidth(target: 340) }

    var gridColumns: Int { max(2, Int((usable + spacing) / (176 + spacing))) }
    var gridPosterWidth: CGFloat { (usable - spacing * CGFloat(gridColumns - 1)) / CGFloat(gridColumns) }

    var heroHeight: CGFloat { min(max(width * 0.5, 460), 780) }
    var heroTitleSize: CGFloat { width < 860 ? 40 : (width < 1400 ? 60 : 76) }
    var pageTitleSize: CGFloat { width < 860 ? 30 : 42 }

    private func itemWidth(target: CGFloat) -> CGFloat {
        let visible = max(1, (usable / target).rounded(.down))
        return (usable - spacing * visible) / (visible + 0.3)
    }
}

private struct LayoutKey: EnvironmentKey {
    static let defaultValue = LayoutMetrics()
}

extension EnvironmentValues {
    var layout: LayoutMetrics {
        get { self[LayoutKey.self] }
        set { self[LayoutKey.self] = newValue }
    }
}

struct PrimaryButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 15, weight: .bold))
            .padding(.horizontal, 24)
            .frame(height: 46)
            .foregroundStyle(.white)
            .background(Theme.accent.opacity(configuration.isPressed ? 0.8 : 1), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            .shadow(color: Theme.accent.opacity(0.35), radius: 14, y: 6)
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
    }
}

struct SecondaryButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 15, weight: .semibold))
            .padding(.horizontal, 22)
            .frame(height: 46)
            .foregroundStyle(.white)
            .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            .background(Color.white.opacity(configuration.isPressed ? 0.22 : 0.12), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(.white.opacity(0.14)))
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
    }
}

struct ProgressBar: View {
    let value: Double
    var height: CGFloat = 4

    var body: some View {
        GeometryReader { geometry in
            ZStack(alignment: .leading) {
                Rectangle().fill(.white.opacity(0.22))
                Rectangle().fill(Theme.accent).frame(width: geometry.size.width * value)
            }
        }
        .frame(height: height)
        .clipShape(Capsule())
    }
}

struct MetaRow: View {
    let movie: Movie

    var body: some View {
        HStack(spacing: 10) {
            if let year = movie.year {
                Text(String(year))
            }
            if movie.duration > 0 {
                Text(movie.duration.runtimeText)
            }
            Text(movie.genre.isEmpty ? movie.kind.singular : movie.genre)
                .padding(.horizontal, 7)
                .padding(.vertical, 2)
                .overlay(RoundedRectangle(cornerRadius: 4).strokeBorder(.white.opacity(0.35)))
        }
        .font(.system(size: 14, weight: .semibold))
        .foregroundStyle(.white.opacity(0.82))
    }
}

struct BrandMark: View {
    var compact = false

    var body: some View {
        HStack(spacing: 8) {
            Image("Logo")
                .resizable()
                .interpolation(.high)
                .scaledToFit()
                .frame(width: 24, height: 24)
            if !compact {
                Text("KINO")
                    .font(.system(size: 19, weight: .black))
                    .tracking(3.5)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Kino")
    }
}

final class DragRegionView: NSView {
    override var mouseDownCanMoveWindow: Bool { true }

    override func mouseDown(with event: NSEvent) {
        if event.clickCount == 2 {
            window?.zoom(nil)
        } else {
            window?.performDrag(with: event)
        }
    }
}

struct DragRegion: NSViewRepresentable {
    func makeNSView(context: Context) -> DragRegionView { DragRegionView() }
    func updateNSView(_ view: DragRegionView, context: Context) {}
}

struct WindowConfigurator: NSViewRepresentable {
    func makeNSView(context: Context) -> NSView {
        let view = NSView()
        DispatchQueue.main.async {
            guard let window = view.window else { return }
            window.titlebarAppearsTransparent = true
            window.titleVisibility = .hidden
            window.backgroundColor = Theme.backgroundNS
            window.isOpaque = true
        }
        return view
    }

    func updateNSView(_ view: NSView, context: Context) {}
}

struct ScrollOffsetKey: PreferenceKey {
    static let defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
        value = nextValue()
    }
}

struct TrackedScrollView<Content: View>: View {
    @Binding var offset: CGFloat
    @ViewBuilder let content: Content

    var body: some View {
        ScrollView(.vertical) {
            content
                .background {
                    GeometryReader { proxy in
                        Color.clear.preference(
                            key: ScrollOffsetKey.self,
                            value: -proxy.frame(in: .named("page")).minY
                        )
                    }
                }
        }
        .coordinateSpace(name: "page")
        .onPreferenceChange(ScrollOffsetKey.self) { value in
            offset = value
        }
    }
}
