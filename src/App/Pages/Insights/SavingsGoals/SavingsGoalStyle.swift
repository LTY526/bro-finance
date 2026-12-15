import Domain
import SwiftUI

enum SavingsGoalPalette {
    struct Swatch: Identifiable, Sendable {
        let name: String
        let label: String
        let color: Color
        var id: String { name }
    }

    static let colors: [Swatch] = [
        Swatch(name: "evergreen", label: "Evergreen", color: Color(red: 0.13, green: 0.56, blue: 0.40)),
        Swatch(name: "teal", label: "Teal", color: Color(red: 0.08, green: 0.58, blue: 0.62)),
        Swatch(name: "blue", label: "Blue", color: Color(red: 0.16, green: 0.48, blue: 0.86)),
        Swatch(name: "indigo", label: "Indigo", color: Color(red: 0.36, green: 0.38, blue: 0.88)),
        Swatch(name: "purple", label: "Purple", color: Color(red: 0.56, green: 0.34, blue: 0.84)),
        Swatch(name: "pink", label: "Rose", color: Color(red: 0.84, green: 0.30, blue: 0.54)),
        Swatch(name: "amber", label: "Amber", color: Color(red: 0.88, green: 0.56, blue: 0.10)),
        Swatch(name: "coral", label: "Coral", color: Color(red: 0.88, green: 0.36, blue: 0.28))
    ]

    static let icons: [String] = [
        "target",
        "airplane",
        "shield.fill",
        "house.fill",
        "car.fill",
        "heart.fill",
        "gift.fill",
        "graduationcap.fill",
        "laptopcomputer",
        "banknote.fill",
        "sparkles",
        "star.fill"
    ]

    static func color(for name: String) -> Color {
        colors.first(where: { $0.name == name })?.color ?? colors[0].color
    }
}

struct PotProgressRing: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let progress: Double
    let icon: String
    let color: Color
    var size: CGFloat = 62
    var lineWidth: CGFloat = 6
    var isReached: Bool = false

    var body: some View {
        let clamped = min(1.0, max(0.0, progress))
        ZStack {
            Circle()
                .stroke(color.opacity(0.16), lineWidth: lineWidth)
            Circle()
                .trim(from: 0, to: clamped)
                .stroke(color, style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
                .rotationEffect(.degrees(-90))
                .animation(reduceMotion ? nil : .smooth, value: clamped)
            Image(systemName: icon)
                .font(.system(size: size * 0.34, weight: .semibold))
                .foregroundStyle(color)
                .accessibilityHidden(true)
        }
        .frame(width: size, height: size)
        .overlay(alignment: .bottomTrailing) {
            if isReached {
                Image(systemName: "checkmark.circle.fill")
                    .font(.system(size: max(16, size * 0.28), weight: .bold))
                    .foregroundStyle(color, Color.financeCard)
                    .offset(x: 2, y: 2)
                    .accessibilityHidden(true)
            }
        }
    }
}
