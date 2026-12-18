import SwiftUI

@main
struct AIHubApp: App {
    @StateObject private var store = ChatStore()
    @State private var selectedTab: Int = 0

    var body: some Scene {
        WindowGroup {
            TabView(selection: $selectedTab) {
                ChatView(selectedTab: $selectedTab)
                    .tabItem {
                        Label("对话", systemImage: "bubble.left.and.bubble.right.fill")
                    }
                    .tag(0)

                KeysSettingsView()
                    .tabItem {
                        Label("密钥", systemImage: "key.fill")
                    }
                    .tag(1)

                ConsolePortalView(selectedTab: $selectedTab)
                    .tabItem {
                        Label("控制台", systemImage: "rectangle.stack.person.crop.fill")
                    }
                    .tag(2)
            }
            .tint(Color(red: 0.01, green: 0.43, blue: 0.72))
            .environmentObject(store)
        }
    }
}
