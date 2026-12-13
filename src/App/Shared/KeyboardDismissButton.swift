import SwiftUI

struct KeyboardDismissButton: View {
    let dismiss: () -> Void

    var body: some View {
        Button("Hide keyboard", systemImage: "keyboard.chevron.compact.down", action: dismiss)
            .labelStyle(.iconOnly)
            .buttonStyle(.borderless)
            .frame(minWidth: 44, minHeight: 44)
            .accessibilityIdentifier("keyboard.hide")
    }
}
