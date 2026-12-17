import SwiftUI

@main
struct AIHubApp: App {
    var body: some Scene {
        WindowGroup {
            WebContainerView()
                .background(Color(.systemBackground).ignoresSafeArea())
        }
    }
}
