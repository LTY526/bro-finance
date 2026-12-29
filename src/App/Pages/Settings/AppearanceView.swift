import SwiftUI

struct AppearanceView: View {
    @Environment(AppearanceStore.self) private var appearance
    @Environment(StyleDebugStore.self) private var styleDebug

    var body: some View {
        let activeAccent = appearance.resolvedAccent(styleDebug: styleDebug)
        let activeOnAccent = appearance.resolvedOnAccent(styleDebug: styleDebug)

        ScrollView {
            BroAppearancePicker(
                mode: Bindable(appearance).mode,
                preset: Bindable(appearance).preset,
                activeAccent: activeAccent,
                onSelectMode: { mode in
                    TrayHaptics.shared.selection()
                    appearance.mode = mode
                },
                onSelectPreset: { preset in
                    TrayHaptics.shared.selection()
                    appearance.selectPreset(preset, styleDebug: styleDebug)
                }
            ) {
                AppearancePreviewCard(
                    preset: appearance.preset,
                    mode: appearance.mode,
                    accentColor: activeAccent,
                    onAccentColor: activeOnAccent,
                    cornerRadius: styleDebug.cardCornerRadius
                )
            }
            .padding(.horizontal, 20)
            .padding(.top, 12)
            .padding(.bottom, 28)
        }
        .background(Color.financePaper)
        .tint(activeAccent)
        .navigationTitle("Appearance")
        .navigationBarTitleDisplayMode(.inline)
    }
}

private struct AppearancePreviewCard: View {
    let preset: ThemePreset
    let mode: AppearanceMode
    let accentColor: Color
    let onAccentColor: Color
    let cornerRadius: Double

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .center, spacing: 8) {
                Text("Preview")
                    .font(.footnote.weight(.medium))
                    .foregroundStyle(.white.opacity(0.78))
                Spacer(minLength: 4)
                Text("\(preset.displayName) · \(mode.displayName)")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(.white.opacity(0.9))
                    .padding(.horizontal, 9)
                    .padding(.vertical, 4)
                    .background(.white.opacity(0.14), in: Capsule())
            }

            VStack(alignment: .leading, spacing: 2) {
                Text("Net worth")
                    .font(.caption.weight(.medium))
                    .foregroundStyle(.white.opacity(0.74))
                Text("$4,280.00")
                    .font(.system(.title, design: .rounded, weight: .bold))
                    .fontWidth(.expanded)
                    .monospacedDigit()
                    .foregroundStyle(preset.heroHighlightColor)
                    .lineLimit(1)
                    .minimumScaleFactor(0.65)
            }

            Divider().overlay(.white.opacity(0.16))

            HStack(spacing: 10) {
                Label("Primary action", systemImage: "checkmark.circle.fill")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(onAccentColor)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 7)
                    .background(accentColor, in: Capsule())

                Spacer(minLength: 4)

                Text("+$620.00")
                    .font(.subheadline.weight(.semibold))
                    .monospacedDigit()
                    .foregroundStyle(preset.heroHighlightColor)
            }
        }
        .foregroundStyle(.white)
        .padding(.horizontal, 18)
        .padding(.vertical, 16)
        .background {
            ZStack(alignment: .trailing) {
                preset.heroSurfaceColor
                Image(systemName: "paintpalette.fill")
                    .resizable()
                    .scaledToFit()
                    .foregroundStyle(.white.opacity(0.06))
                    .frame(width: 156)
                    .rotationEffect(.degrees(-12))
                    .offset(x: 42)
                    .accessibilityHidden(true)
            }
            .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Theme preview: \(preset.displayName), \(mode.displayName) mode")
        .accessibilityIdentifier("appearance.preview")
    }
}
