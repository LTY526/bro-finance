import SwiftUI
import UIKit

extension View {
    func withStyleDebugOverlay() -> some View {
        modifier(StyleDebugOverlayModifier(bottomInset: 0))
    }
}

extension TabView {
    @MainActor
    func withStyleDebugOverlay() -> some View {
        modifier(StyleDebugOverlayModifier(bottomInset: 64))
    }
}

private struct StyleDebugOverlayModifier: ViewModifier {
    let bottomInset: CGFloat
    @Environment(StyleDebugStore.self) private var injectedStore: StyleDebugStore?
    @State private var dockAtTop = false

    func body(content: Content) -> some View {
        let store = injectedStore ?? .shared
        let showOverlay = StyleDebugStore.isEnabled && store.showOverlay
        content
            .overlay(alignment: .bottomLeading) {
                if showOverlay {
                    toggleButton(store: store)
                        .padding(.leading, 20)
                        .padding(.bottom, 16)
                        .padding(.bottom, bottomInset)
                }
            }
            .overlay(alignment: dockAtTop ? .top : .bottom) {
                if showOverlay && store.isPanelOpen {
                    StyleDebugPanel(store: store, dockAtTop: $dockAtTop)
                        .padding(.horizontal, 12)
                        .padding(.top, dockAtTop ? 60 : 0)
                        .padding(.bottom, bottomInset + 66)
                        .transition(.move(edge: dockAtTop ? .top : .bottom).combined(with: .opacity))
                }
            }
            .animation(.snappy(duration: 0.24), value: store.isPanelOpen)
            .animation(.snappy(duration: 0.24), value: dockAtTop)
    }

    private func toggleButton(store: StyleDebugStore) -> some View {
        Button {
            store.isPanelOpen.toggle()
        } label: {
            Image(systemName: store.isPanelOpen ? "xmark" : "slider.horizontal.3")
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(.primary)
                .frame(width: 38, height: 38)
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .glassEffect(.regular.interactive(), in: .circle)
        .accessibilityLabel(store.isPanelOpen ? "Close Style Debug" : "Open Style Debug")
        .accessibilityIdentifier("styleDebug.toggle")
    }
}

private struct StyleDebugPanel: View {
    @Bindable var store: StyleDebugStore
    @Binding var dockAtTop: Bool
    @State private var didCopy = false
    @State private var copyResetTask: Task<Void, Never>?

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider()
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    transactionUISection
                    Divider()
                    accentSection
                    Divider()
                    typographySection
                    Divider()
                    layoutSection
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 12)
            }
        }
        .frame(maxWidth: 420, maxHeight: 340)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .stroke(Color.primary.opacity(0.12), lineWidth: 1)
        }
        .shadow(color: .black.opacity(0.16), radius: 18, y: 8)
        .accessibilityIdentifier("styleDebug.panel")
        .onDisappear {
            copyResetTask?.cancel()
            copyResetTask = nil
        }
    }

    private var header: some View {
        HStack(spacing: 8) {
            Label("Style Debug", systemImage: "slider.horizontal.3")
                .font(.caption.weight(.bold))
                .foregroundStyle(.primary)
                .lineLimit(1)

            Spacer(minLength: 4)

            Button {
                dockAtTop.toggle()
            } label: {
                Image(systemName: dockAtTop ? "arrow.down.to.line" : "arrow.up.to.line")
                    .font(.caption.weight(.semibold))
                    .frame(width: 26, height: 26)
                    .background(Color.primary.opacity(0.08), in: Circle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(dockAtTop ? "Dock panel at bottom" : "Dock panel at top")
            .accessibilityIdentifier("styleDebug.dockToggle")

            Button {
                UIPasteboard.general.string = store.exportedJSON
                didCopy = true
                copyResetTask?.cancel()
                copyResetTask = Task {
                    try? await Task.sleep(for: .seconds(1.5))
                    guard !Task.isCancelled else { return }
                    didCopy = false
                }
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: didCopy ? "checkmark" : "doc.on.doc")
                    Text(didCopy ? "Copied" : "Copy JSON")
                }
                .font(.caption2.weight(.semibold))
                .foregroundStyle(didCopy ? store.onAccentColor : .primary)
                .padding(.horizontal, 8)
                .padding(.vertical, 5)
                .background(
                    didCopy ? store.accentColor : Color.primary.opacity(0.08),
                    in: Capsule()
                )
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("styleDebug.copyJSON")

            Button {
                store.resetDefaults()
            } label: {
                Text("Reset")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(.primary)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 5)
                    .background(Color.primary.opacity(0.08), in: Capsule())
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("styleDebug.reset")

            Button {
                store.isPanelOpen = false
            } label: {
                Image(systemName: "xmark")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(.secondary)
                    .frame(width: 26, height: 26)
                    .background(Color.primary.opacity(0.08), in: Circle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Close")
            .accessibilityIdentifier("styleDebug.close")
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
    }

    private var transactionUISection: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("Transaction UI")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                Spacer()
                Text(store.transactionUIStyle.displayName)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(store.accentColor)
            }

            Picker("Transaction UI", selection: $store.transactionUIStyle) {
                ForEach(StyleDebugStore.TransactionUIStyle.allCases) { style in
                    Text(style.displayName).tag(style)
                }
            }
            .pickerStyle(.segmented)
            .accessibilityIdentifier("styleDebug.transactionUI")
        }
    }

    private var accentSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("Accent")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                Spacer()
                Text(store.accentPreset.displayName)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(store.accentColor)
            }

            HStack(spacing: 10) {
                ForEach(StyleDebugStore.AccentPreset.allCases) { preset in
                    let isSelected = store.accentPreset == preset
                    Button {
                        store.accentPreset = preset
                    } label: {
                        ZStack {
                            Circle()
                                .fill(preset.color)
                                .frame(width: 26, height: 26)
                            if isSelected {
                                Image(systemName: "checkmark")
                                    .font(.system(size: 11, weight: .bold))
                                    .foregroundStyle(preset.onAccentColor)
                            }
                        }
                        .padding(2)
                        .overlay {
                            if isSelected {
                                Circle()
                                    .stroke(preset.color, lineWidth: 2)
                            }
                        }
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(preset.displayName)
                    .accessibilityAddTraits(isSelected ? .isSelected : [])
                    .accessibilityIdentifier("styleDebug.accent.\(preset.rawValue)")
                }
            }
        }
    }

    private var typographySection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Typography")
                .font(.caption2.weight(.bold))
                .foregroundStyle(.secondary)
                .textCase(.uppercase)

            StyleDebugSliderRow(
                title: "Field Label",
                value: $store.fieldLabelSize,
                range: StyleDebugStore.Ranges.fieldLabelSize,
                step: 0.5
            )
            StyleDebugSliderRow(
                title: "Field Value",
                value: $store.fieldValueSize,
                range: StyleDebugStore.Ranges.fieldValueSize,
                step: 0.5
            )
            StyleDebugSliderRow(
                title: "Amount Value",
                value: $store.amountValueSize,
                range: StyleDebugStore.Ranges.amountValueSize,
                step: 0.5
            )
        }
    }

    private var layoutSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Layout & Spacing")
                .font(.caption2.weight(.bold))
                .foregroundStyle(.secondary)
                .textCase(.uppercase)

            StyleDebugSliderRow(
                title: "Form Row Height",
                value: $store.formRowHeight,
                range: StyleDebugStore.Ranges.formRowHeight,
                step: 1
            )
            StyleDebugSliderRow(
                title: "Tray Height",
                value: $store.trayHeight,
                range: StyleDebugStore.Ranges.trayHeight,
                step: 1
            )
            StyleDebugSliderRow(
                title: "Tray Bottom Pad",
                value: $store.trayBottomPadding,
                range: StyleDebugStore.Ranges.trayBottomPadding,
                step: 1
            )
            StyleDebugSliderRow(
                title: "Keyboard Bar Gap",
                value: $store.keyboardBarGap,
                range: StyleDebugStore.Ranges.keyboardBarGap,
                step: 1
            )
            StyleDebugSliderRow(
                title: "Card Corner Radius",
                value: $store.cardCornerRadius,
                range: StyleDebugStore.Ranges.cardCornerRadius,
                step: 1
            )
        }
    }
}

private struct StyleDebugSliderRow: View {
    let title: String
    @Binding var value: Double
    let range: ClosedRange<Double>
    let step: Double

    var body: some View {
        VStack(spacing: 2) {
            HStack {
                Text(title)
                    .font(.caption.weight(.medium))
                    .foregroundStyle(.primary)
                Spacer()
                Text(formattedPoints(value))
                    .font(.caption.monospacedDigit().weight(.semibold))
                    .foregroundStyle(.secondary)
            }
            Slider(value: $value, in: range, step: step)
                .controlSize(.mini)
        }
    }

    private func formattedPoints(_ raw: Double) -> String {
        let rounded = (raw * 10).rounded() / 10
        if rounded.truncatingRemainder(dividingBy: 1) == 0 {
            return "\(Int(rounded)) pt"
        }
        return String(format: "%.1f pt", rounded)
    }
}
