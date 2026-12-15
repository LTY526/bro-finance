import Foundation
import SwiftUI

enum EditorialLayoutMetrics {
    static let screenHorizontalPadding: CGFloat = 16
    static let outerCardPadding: CGFloat = 12
    static let headerHorizontalInset: CGFloat = 6
    static let summaryTileRadius: CGFloat = 16
    static let insetRowHorizontalPadding: CGFloat = 12
    static let insetRowSpacing: CGFloat = 8
    static let sectionSpacing: CGFloat = 16
    static let tabBarScrollClearance: CGFloat = 88

    static func innerCornerRadius(for cardRadius: CGFloat) -> CGFloat {
        max(10, cardRadius - outerCardPadding)
    }
}

struct EditorialSheetHeader: View {
    @Environment(\.registryTheme) private var theme

    let title: String
    let cancelIdentifier: String
    let confirmTitle: String
    let confirmEnabled: Bool
    let confirmIdentifier: String
    let onCancel: () -> Void
    let onConfirm: () -> Void

    init(
        title: String,
        cancelIdentifier: String,
        confirmTitle: String,
        confirmEnabled: Bool = true,
        confirmIdentifier: String,
        onCancel: @escaping () -> Void,
        onConfirm: @escaping () -> Void
    ) {
        self.title = title
        self.cancelIdentifier = cancelIdentifier
        self.confirmTitle = confirmTitle
        self.confirmEnabled = confirmEnabled
        self.confirmIdentifier = confirmIdentifier
        self.onCancel = onCancel
        self.onConfirm = onConfirm
    }

    var body: some View {
        HStack(spacing: 10) {
            ZStack(alignment: .leading) {
                confirmLabel
                    .hidden()
                    .accessibilityHidden(true)

                Button(action: onCancel) {
                    Image(systemName: "xmark")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.primary)
                        .frame(width: 36, height: 36)
                        .background(Color.financeCard, in: Circle())
                        .overlay(Circle().stroke(Color.primary.opacity(0.08), lineWidth: 1))
                        .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Cancel")
                .accessibilityIdentifier(cancelIdentifier)
            }

            Text(title)
                .font(.headline.weight(.semibold))
                .foregroundStyle(.primary)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                .frame(maxWidth: .infinity)
                .multilineTextAlignment(.center)
                .accessibilityAddTraits(.isHeader)

            Button(action: onConfirm) {
                confirmLabel
            }
            .buttonStyle(.plain)
            .disabled(!confirmEnabled)
            .accessibilityIdentifier(confirmIdentifier)
        }
    }

    private var confirmLabel: some View {
        Text(confirmTitle)
            .font(.subheadline.weight(.bold))
            .lineLimit(1)
            .minimumScaleFactor(0.85)
            .foregroundStyle(confirmEnabled ? theme.onAccent : Color.secondary)
            .padding(.horizontal, 16)
            .padding(.vertical, 6)
            .frame(minHeight: 36)
            .background(Capsule().fill(confirmEnabled ? Color.financeAccent : Color.financeCard))
            .overlay(
                Capsule().stroke(
                    confirmEnabled ? Color.financeAccent : Color.primary.opacity(0.08),
                    lineWidth: 1
                )
            )
            .contentShape(Capsule())
    }
}

struct EditorialSummaryTile: View {
    let title: String
    let value: Text
    let accented: Bool
    let accessibilityIdentifier: String?

    init(
        title: String,
        value: Text,
        accented: Bool = false,
        accessibilityIdentifier: String? = nil
    ) {
        self.title = title
        self.value = value
        self.accented = accented
        self.accessibilityIdentifier = accessibilityIdentifier
    }

    var body: some View {
        let shape = RoundedRectangle(
            cornerRadius: EditorialLayoutMetrics.summaryTileRadius,
            style: .continuous
        )

        VStack(spacing: 3) {
            Text(title)
                .font(.caption.weight(.medium))
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
            value
                .font(.headline.weight(.bold).monospacedDigit())
                .foregroundStyle(accented ? Color.financeAccent : .primary)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 12)
        .padding(.horizontal, EditorialLayoutMetrics.insetRowHorizontalPadding)
        .background(
            shape.fill(accented ? Color.financeAccent.opacity(0.10) : Color.financeCard)
        )
        .overlay(
            shape.stroke(
                accented ? Color.financeAccent.opacity(0.28) : Color.primary.opacity(0.08),
                lineWidth: 1
            )
        )
        .accessibilityElement(children: .combine)
        .modifier(OptionalAccessibilityIdentifierModifier(identifier: accessibilityIdentifier))
    }
}

struct EditorialCardContainer<Content: View>: View {
    let title: String
    let trailing: String?
    let footer: String?
    private let content: Content

    init(
        title: String,
        trailing: String? = nil,
        footer: String? = nil,
        @ViewBuilder content: () -> Content
    ) {
        self.title = title
        self.trailing = trailing
        self.footer = footer
        self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(title)
                    .font(.caption.weight(.bold))
                    .tracking(0.8)
                    .textCase(.uppercase)
                    .foregroundStyle(.secondary)
                    .accessibilityAddTraits(.isHeader)
                if let trailing, !trailing.isEmpty {
                    Spacer(minLength: 8)
                    Text(trailing)
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(Color.financeAccent)
                        .multilineTextAlignment(.trailing)
                }
            }
            .padding(.horizontal, EditorialLayoutMetrics.headerHorizontalInset)
            .padding(.top, 2)

            content

            if let footer, !footer.isEmpty {
                Text(footer)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, EditorialLayoutMetrics.headerHorizontalInset)
                    .padding(.top, 2)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(EditorialLayoutMetrics.outerCardPadding)
        .registrySurface()
    }
}

struct EditorialInsetSubCardModifier: ViewModifier {
    @Environment(\.registryTheme) private var theme
    let highlighted: Bool

    func body(content: Content) -> some View {
        let radius = EditorialLayoutMetrics.innerCornerRadius(for: theme.metrics.cardRadius)
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)

        content
            .background(Color.financePaper, in: shape)
            .clipShape(shape)
            .overlay {
                shape.strokeBorder(
                    highlighted ? Color.financeAccent : Color.primary.opacity(0.08),
                    lineWidth: highlighted ? 1.5 : 1
                )
            }
    }
}

extension View {
    func editorialInsetSubCard(highlighted: Bool = false) -> some View {
        modifier(EditorialInsetSubCardModifier(highlighted: highlighted))
    }
}

enum EditorialDateFormat {
    static func dayMonth(
        _ date: Date,
        calendar: Calendar = .current,
        locale: Locale = .current,
        timeZone: TimeZone? = nil
    ) -> String {
        date.formatted(
            Date.VerbatimFormatStyle(
                format: "\(day: .defaultDigits) \(month: .abbreviated)",
                locale: locale,
                timeZone: timeZone ?? calendar.timeZone,
                calendar: calendar
            )
        )
    }

    static func dayMonthYear(
        _ date: Date,
        calendar: Calendar = .current,
        locale: Locale = .current,
        timeZone: TimeZone? = nil
    ) -> String {
        date.formatted(
            Date.VerbatimFormatStyle(
                format: "\(day: .defaultDigits) \(month: .abbreviated) \(year: .padded(4))",
                locale: locale,
                timeZone: timeZone ?? calendar.timeZone,
                calendar: calendar
            )
        )
    }
}

private struct OptionalAccessibilityIdentifierModifier: ViewModifier {
    let identifier: String?

    @ViewBuilder
    func body(content: Content) -> some View {
        if let identifier, !identifier.isEmpty {
            content.accessibilityIdentifier(identifier)
        } else {
            content
        }
    }
}
