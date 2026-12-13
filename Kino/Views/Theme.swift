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
    static let background = Color(hex: 0x0A0A0C)
    static let sidebar = Color(hex: 0x141417)
    static let border = Color(hex: 0x222226)
    static let surface = Color(hex: 0x141417)
    static let surfaceHigh = Color(hex: 0x1C1C20)
    static let selected = Color(hex: 0x2A2A2F)
    static let track = Color(hex: 0x2C2C31)
    static let segment = Color(hex: 0x3A3A40)
    static let text = Color(hex: 0xF5F5F7)
    static let textSecondary = Color(hex: 0x8E8E93)
    static let textTertiary = Color(hex: 0xAEAEB2)
    static let rowText = Color(hex: 0xD1D1D6)
    static let label = Color(hex: 0xC7C7CC)
    static let accent = Color(hex: 0xE9A15B)
    static let green = Color(hex: 0x30D158)
    static let danger = Color(hex: 0xFF6961)
    static let backgroundNS = NSColor(red: 0.039, green: 0.039, blue: 0.047, alpha: 1)

    static func palette(for seed: String) -> (background: Color, shape: Color) {
        let value = seed.unicodeScalars.reduce(UInt32(7)) { ($0 &* 31) &+ $1.value }
        let hue = Double(value % 360) / 360
        return (
            Color(hue: hue, saturation: 0.42, brightness: 0.2),
            Color(hue: hue, saturation: 0.5, brightness: 0.86)
        )
    }
}

struct LayoutMetrics: Equatable {
    var width: CGFloat = 1208

    var gutter: CGFloat { width < 700 ? 24 : 40 }
    var usable: CGFloat { max(width - gutter * 2, 240) }
    var posterColumns: Int { max(2, Int((usable + 16) / 156)) }
    var landscapeColumns: Int { max(1, Int((usable + 20) / 270)) }
    var heroHeight: CGFloat { min(max(400, width * 0.33), 560) }
    var heroTitleSize: CGFloat { width < 700 ? 44 : 64 }
    var wideImport: Bool { width >= 980 }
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

private struct StyledButtonBody: View {
    let configuration: ButtonStyle.Configuration
    let background: Color
    let foreground: Color
    let horizontalPadding: CGFloat
    @Environment(\.isEnabled) private var isEnabled

    var body: some View {
        configuration.label
            .font(.system(size: 15, weight: .semibold))
            .foregroundStyle(foreground)
            .padding(.horizontal, horizontalPadding)
            .frame(height: 44)
            .background(background, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            .opacity(isEnabled ? (configuration.isPressed ? 0.8 : 1) : 0.4)
            .contentShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
    }
}

struct PrimaryButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        StyledButtonBody(configuration: configuration, background: Theme.text, foreground: Theme.background, horizontalPadding: 24)
    }
}

struct SecondaryButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        StyledButtonBody(configuration: configuration, background: Color.white.opacity(0.16), foreground: Theme.text, horizontalPadding: 20)
    }
}

struct DarkButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        StyledButtonBody(configuration: configuration, background: Theme.surfaceHigh, foreground: Theme.text, horizontalPadding: 20)
    }
}

struct ProgressBar: View {
    let value: Double
    var height: CGFloat = 4
    var track: Color = Color.white.opacity(0.25)

    var body: some View {
        GeometryReader { geometry in
            ZStack(alignment: .leading) {
                Capsule().fill(track)
                Capsule().fill(Theme.text).frame(width: geometry.size.width * min(max(value, 0), 1))
            }
        }
        .frame(height: height)
    }
}

struct MetaRow: View {
    let movie: Movie

    var body: some View {
        Text(movie.metaLine)
            .font(.system(size: 14))
            .foregroundStyle(Theme.label)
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
                .foregroundStyle(Theme.text)
                .frame(width: 36, height: 36)
                .background(Color.white.opacity(hovering ? 0.2 : 0.1), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .help(help)
        .accessibilityLabel(help)
    }
}

struct SectionView<Content: View>: View {
    let title: String
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(title)
                .font(.system(size: 20, weight: .bold))
                .foregroundStyle(Theme.text)
            content
        }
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
        }
        return view
    }

    func updateNSView(_ view: NSView, context: Context) {}
}
