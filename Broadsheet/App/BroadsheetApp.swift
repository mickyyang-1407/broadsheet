import SwiftUI

@main
struct BroadsheetApp: App {
    @State private var store = NewsStore()

    var body: some Scene {
        WindowGroup {
            RootBroadsheetView(store: store)
                .tint(EditorialTheme.crimsonAccent)
        }
    }
}
