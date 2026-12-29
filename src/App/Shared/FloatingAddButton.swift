import SwiftUI

struct FloatingAddButton: View {
    let label: LocalizedStringKey
    let identifier: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: "plus")
                .font(.title2.weight(.semibold))
                .foregroundStyle(BroColor.onAccent)
                .frame(width: 56, height: 56)
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .glassEffect(.regular.tint(BroColor.glassTint(BroColor.accent)).interactive(), in: .circle)
        .accessibilityLabel(label)
        .accessibilityIdentifier(identifier)
    }
}
