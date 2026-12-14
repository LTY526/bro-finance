import SwiftUI

@main
struct FinanceApp: App {
    @State private var launch: Result<AppModel, Error> = Result { try AppModel.open() }
    @State private var styleDebug = StyleDebugStore.shared

    var body: some Scene {
        WindowGroup {
            Group {
                switch launch {
                case .success(let model):
                    AppShell()
                        .environment(model)
                case .failure(let error):
                    ContentUnavailableView {
                        Label("Couldn’t open your ledger", systemImage: "lock.doc")
                    } description: {
                        Text(error.localizedDescription)
                    } actions: {
                        Button("Try again") { launch = Result { try AppModel.open() } }
                            .buttonStyle(.registry)
                    }
                    .padding()
                }
            }
            .environment(styleDebug)
            .registryTheme(.finance(using: styleDebug))
            .tint(styleDebug.accentColor)
        }
    }
}
