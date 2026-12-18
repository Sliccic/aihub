import SwiftUI

@main
struct AIHubApp: App {
    @StateObject private var manager = ConsoleWebManager()

    var body: some Scene {
        WindowGroup {
            MainTabView()
                .environmentObject(manager)
        }
    }
}
