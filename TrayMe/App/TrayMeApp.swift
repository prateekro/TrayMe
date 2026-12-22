import AppKit
import SwiftUI

@main
struct TrayMeApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate

    var body: some Scene {
        // The app has no window of its own. This scene only provides the standard
        // menus, which copy, paste and undo need.
        Settings { EmptyView() }
            .commands {
                CommandGroup(replacing: .appSettings) {
                    Button("Settings…") { delegate.showSettings() }
                        .keyboardShortcut(",")
                }
            }
    }
}
