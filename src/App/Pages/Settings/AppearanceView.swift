import SwiftUI

struct AppearanceView: View {
    @Environment(AppearanceStore.self) private var appearance
    @Environment(StyleDebugStore.self) private var styleDebug

    private let presetColumns = [
        GridItem(.flexible(), spacing: 12),
        GridItem(.flexible(), spacing: 12)
    ]

    var body: some View {
        let activeAccent = appearance.resolvedAccent(styleDebug: styleDebug)
        let activeOnAccent = appearance.resolvedOnAccent(styleDebug: styleDebug)

        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                AppearancePreviewCard(
                    preset: appearance.preset,
                    mode: appearance.mode,
                    accentColor: activeAccent,
                    onAccentColor: activeOnAccent,
                    cornerRadius: styleDebug.cardCornerRadius
                )
                modeSection(activeAccent: activeAccent)
                presetSection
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

    private func modeSection(activeAccent: Color) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Mode")
                .font(.headline)
                .accessibilityAddTraits(.isHeader)

            HStack(spacing: 10) {
                ForEach(AppearanceMode.allCases) { mode in
                    AppearanceModeTile(
                        mode: mode,
                        isSelected: appearance.mode == mode,
                        accentColor: activeAccent
                    ) {
                        guard appearance.mode != mode else { return }
                        TrayHaptics.shared.selection()
                        appearance.mode = mode
                    }
                }
            }
        }
    }

    private var presetSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Color Theme")
                .font(.headline)
                .accessibilityAddTraits(.isHeader)

            LazyVGrid(columns: presetColumns, spacing: 12) {
                ForEach(ThemePreset.allCases) { preset in
                    ThemePresetTile(
                        preset: preset,
                        isSelected: appearance.preset == preset
                    ) {
                        TrayHaptics.shared.selection()
                        appearance.selectPreset(preset, styleDebug: styleDebug)
                    }
                }
            }
        }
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

private struct AppearanceModeTile: View {
    let mode: AppearanceMode
    let isSelected: Bool
    let accentColor: Color
    let action: () -> Void

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 16, style: .continuous)

        Button(action: action) {
            VStack(spacing: 8) {
                Image(systemName: mode.systemImage)
                    .font(.title3.weight(.semibold))
                    .foregroundStyle(isSelected ? accentColor : .secondary)
                    .frame(height: 24)
                Text(mode.displayName)
                    .font(.subheadline.weight(isSelected ? .semibold : .medium))
                    .foregroundStyle(isSelected ? .primary : .secondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 14)
            .padding(.horizontal, 8)
            .background(
                isSelected ? accentColor.opacity(0.12) : Color.financeCard,
                in: shape
            )
            .overlay {
                shape.stroke(
                    isSelected ? accentColor : Color.primary.opacity(0.06),
                    lineWidth: isSelected ? 2 : 1
                )
            }
            .contentShape(shape)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(mode.displayName)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
        .accessibilityIdentifier("appearance.mode.\(mode.rawValue)")
    }
}

private struct ThemePresetTile: View {
    let preset: ThemePreset
    let isSelected: Bool
    let action: () -> Void

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 18, style: .continuous)

        Button(action: action) {
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 8) {
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .fill(preset.heroSurfaceColor)
                        .frame(height: 36)
                        .overlay(alignment: .leading) {
                            HStack(spacing: 6) {
                                Capsule()
                                    .fill(preset.heroHighlightColor)
                                    .frame(width: 22, height: 6)
                                Circle()
                                    .fill(preset.accentColor)
                                    .frame(width: 12, height: 12)
                                    .overlay {
                                        Circle().stroke(.white.opacity(0.35), lineWidth: 1)
                                    }
                            }
                            .padding(.horizontal, 10)
                        }
                }

                HStack(alignment: .center, spacing: 6) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(preset.displayName)
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.primary)
                            .lineLimit(1)
                        Text(preset.subtitle)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }

                    Spacer(minLength: 4)

                    if isSelected {
                        Image(systemName: "checkmark.circle.fill")
                            .font(.body.weight(.semibold))
                            .foregroundStyle(preset.accentColor)
                            .accessibilityHidden(true)
                    } else {
                        Circle()
                            .stroke(Color.primary.opacity(0.16), lineWidth: 1.5)
                            .frame(width: 18, height: 18)
                            .accessibilityHidden(true)
                    }
                }
            }
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.financeCard, in: shape)
            .overlay {
                shape.stroke(
                    isSelected ? preset.accentColor : Color.primary.opacity(0.06),
                    lineWidth: isSelected ? 2 : 1
                )
            }
            .contentShape(shape)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(preset.displayName), \(preset.subtitle)")
        .accessibilityAddTraits(isSelected ? .isSelected : [])
        .accessibilityIdentifier("appearance.preset.\(preset.rawValue)")
    }
}
