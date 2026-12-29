import SwiftUI

@main
struct MyApp: App {
    @State private var store = CommuteStore()

    init() {
        RelayPanelTypography.registerBundledFontsIfNeeded()
    }

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environment(store)
        }
    }
}
