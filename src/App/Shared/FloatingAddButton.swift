import SwiftUI

struct FloatingAddButton: View {
    let label: LocalizedStringKey
    let identifier: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: "plus")
                .font(.title2.weight(.semibold))
                .foregroundStyle(RegistryTheme.finance.onAccent)
                .frame(width: 56, height: 56)
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .glassEffect(.regular.tint(Color.financeAccent).interactive(), in: .circle)
        .accessibilityLabel(label)
        .accessibilityIdentifier(identifier)
    }
}
