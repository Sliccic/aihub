import SwiftUI

@main
struct AIHubApp: App {
    @StateObject private var manager = ConsoleWebManager()
    @StateObject private var session = SessionStore.shared

    var body: some Scene {
        WindowGroup {
            MainTabView()
                .environmentObject(manager)
                .environmentObject(session)
        }
    }
}