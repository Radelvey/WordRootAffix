import SwiftUI
import SwiftData

@main
struct WordRootAffixApp: App {
    var body: some Scene {
        WindowGroup {
            ContentView()
        }
        .modelContainer(for: [RootEntry.self, WordEntry.self])
        .defaultSize(width: 1120, height: 780)

        Settings {
            SettingsView()
        }
    }
}
