import SwiftUI

@main struct OrbitApp: App {
    @State private var library = Library()
    var body: some Scene {
        WindowGroup(for: QuickConnect.self) { request in
            HomeView(library: library, windowRequest: request)
                .environment(library.previews)
                .defaultAppStorage(library.defaults)
        }
    }
}
