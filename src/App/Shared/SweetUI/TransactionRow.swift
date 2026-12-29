import SwiftUI

/// A display-only transaction row. Selection belongs to the containing block or app.
public struct TransactionRow: View {
    public enum Tone: String, Codable, Sendable {
        case neutral
        case positive
        case negative
    }

    private let title: Text
    private let subtitle: Text
    private let amount: Text
    private let systemImage: String
    private var tone: Tone = .neutral

    public init(
        title: Text,
        subtitle: Text,
        amount: Text,
        systemImage: String
    ) {
        self.title = title
        self.subtitle = subtitle
        self.amount = amount
        self.systemImage = systemImage
    }

    /// Sets the semantic tone. Defaults to neutral.
    public func broTone(_ tone: Tone) -> Self {
        var copy = self
        copy.tone = tone
        return copy
    }

    public var body: some View {
        TransactionRowContent(
            title: title,
            subtitle: subtitle,
            amount: amount,
            systemImage: systemImage,
            tone: tone
        )
    }
}

private struct TransactionRowContent: View {
    @Environment(\.broTheme) private var theme
    @Environment(\.broListDensity) private var density
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    let title: Text
    let subtitle: Text
    let amount: Text
    let systemImage: String
    let tone: TransactionRow.Tone

    var body: some View {
        row.accessibilityValue(toneDescription ?? Text(verbatim: ""))
    }

    private var row: some View {
        Group {
            if dynamicTypeSize.isAccessibilitySize {
                VStack(alignment: .leading, spacing: density.iconToTextGap) {
                    HStack(spacing: density.iconToTextGap) {
                        TransactionIcon(systemImage: systemImage, tone: tone)
                        TransactionLabels(title: title, subtitle: subtitle)
                    }
                    TransactionAmount(amount: amount, tone: tone)
                        .frame(maxWidth: .infinity, alignment: .trailing)
                }
            } else {
                HStack(spacing: density.iconToTextGap) {
                    TransactionIcon(systemImage: systemImage, tone: tone)
                    TransactionLabels(title: title, subtitle: subtitle)
                        .lineLimit(1)
                        .minimumScaleFactor(0.85)
                        .truncationMode(.tail)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .layoutPriority(0)
                    TransactionAmount(amount: amount, tone: tone)
                        .lineLimit(1)
                        .minimumScaleFactor(0.75)
                        .layoutPriority(1)
                }
            }
        }
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }

    private var toneDescription: Text? {
        switch tone {
        case .neutral:
            nil
        case .positive:
            Text("Positive amount")
        case .negative:
            Text("Negative amount")
        }
    }
}

private struct TransactionIcon: View {
    @Environment(\.broTheme) private var theme
    @Environment(\.broListDensity) private var density
    @ScaledMetric(relativeTo: .body) private var roomyDiameter: CGFloat = 40
    @ScaledMetric(relativeTo: .body) private var compactDiameter: CGFloat = 36

    let systemImage: String
    let tone: TransactionRow.Tone

    private var diameter: CGFloat {
        density == .roomy ? roomyDiameter : compactDiameter
    }

    var body: some View {
        Image(systemName: systemImage)
            .font(.body.weight(.semibold))
            .foregroundStyle(toneColor)
            .frame(width: diameter, height: diameter)
            .background(toneColor.opacity(0.12), in: Circle())
            .accessibilityHidden(true)
    }

    private var toneColor: Color {
        color(for: tone, theme: theme)
    }
}

private struct TransactionLabels: View {
    @Environment(\.broTheme) private var theme

    let title: Text
    let subtitle: Text

    var body: some View {
        VStack(alignment: .leading, spacing: theme.metrics.compactSpacing / 2) {
            title
                .font(.body.weight(.medium))
            subtitle
                .font(.footnote)
                .foregroundStyle(.secondary)
        }
    }
}

private struct TransactionAmount: View {
    @Environment(\.broTheme) private var theme

    let amount: Text
    let tone: TransactionRow.Tone

    var body: some View {
        amount
            .font(.body.weight(.semibold))
            .monospacedDigit()
            .foregroundStyle(color(for: tone, theme: theme))
    }
}

private func color(for tone: TransactionRow.Tone, theme: BroTheme) -> Color {
    switch tone {
    case .neutral:
        .secondary
    case .positive:
        theme.positive
    case .negative:
        theme.negative
    }
}
