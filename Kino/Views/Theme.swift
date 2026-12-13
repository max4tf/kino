import SwiftUI

enum Theme {
    static let background = Color(red: 0.039, green: 0.039, blue: 0.047)
    static let card = Color(red: 0.11, green: 0.11, blue: 0.125)
    static let accent = Color(red: 0.914, green: 0.631, blue: 0.357)

    static func tint(for seed: String) -> Color {
        let value = seed.unicodeScalars.reduce(UInt32(7)) { ($0 &* 31) &+ $1.value }
        let hue = Double(value % 360) / 360
        return Color(hue: hue, saturation: 0.45, brightness: 0.32)
    }
}

struct PrimaryButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 15, weight: .semibold))
            .padding(.horizontal, 22)
            .frame(height: 44)
            .foregroundStyle(.black)
            .background(
                Color.white.opacity(configuration.isPressed ? 0.75 : 1),
                in: RoundedRectangle(cornerRadius: 10, style: .continuous)
            )
    }
}

struct SecondaryButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 15, weight: .semibold))
            .padding(.horizontal, 20)
            .frame(height: 44)
            .foregroundStyle(.white)
            .background(
                Color.white.opacity(configuration.isPressed ? 0.24 : 0.16),
                in: RoundedRectangle(cornerRadius: 10, style: .continuous)
            )
    }
}

struct ProgressBar: View {
    let value: Double

    var body: some View {
        GeometryReader { geometry in
            ZStack(alignment: .leading) {
                Capsule().fill(.white.opacity(0.25))
                Capsule().fill(.white).frame(width: geometry.size.width * value)
            }
        }
        .frame(height: 4)
    }
}
