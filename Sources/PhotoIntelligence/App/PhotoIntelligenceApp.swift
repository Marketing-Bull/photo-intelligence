import SwiftUI

@main
struct PhotoIntelligenceApp: App {
    var body: some Scene {
        WindowGroup("Photo Intelligence") {
            LibrarySearchView()
                .frame(minWidth: 760, minHeight: 520)
        }
        .defaultSize(width: 1_020, height: 680)
        .commands {
            CommandGroup(replacing: .newItem) {}
        }
    }
}
