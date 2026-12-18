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

                ModelsHubView(selectedTab: $selectedTab)
                    .tabItem {
                        Label("模型", systemImage: "square.grid.2x2.fill")
                    }
                    .tag(1)

                ConsoleWebTabView(selectedTab: $selectedTab)
                    .tabItem {
                        Label("控制台", systemImage: "globe.asia.australia.fill")
                    }
                    .tag(2)

                UsageStatsView()
                    .tabItem {
                        Label("统计", systemImage: "chart.bar.fill")
                    }
                    .tag(3)

                KeysSettingsView()
                    .tabItem {
                        Label("密钥", systemImage: "key.fill")
                    }
                    .tag(4)
            }
            .tint(Color(red: 0.01, green: 0.43, blue: 0.72))
            .preferredColorScheme(store.settings.themeMode.colorScheme)
            .environmentObject(store)
        }
    }
}
