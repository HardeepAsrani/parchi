import SwiftUI

/// The app's entry point.
///
/// Parchi is a menu bar app: `LSUIElement = YES` in the build settings hides
/// its Dock icon and menu bar menus, so the status bar icon is the only way in
/// (plus the global hotkey).
@main
struct ParchiApp: App {
    /// SwiftUI apps don't have an app delegate by default. This adaptor gives
    /// us one, so we can set up the status bar item when the app launches.
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate

    var body: some Scene {
        // An app needs at least one scene. Parchi's Settings window is its
        // own (see SettingsWindowController); this standard one only passes
        // ⌘, on to it.
        Settings {
            SettingsRedirect(open: { AppModel.shared.openSettings?() })
        }
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    let model = AppModel.shared
    private var statusBar: StatusBarController?
    private lazy var settingsWindow = SettingsWindowController(model: model)

    func applicationDidFinishLaunching(_ notification: Notification) {
        #if DEBUG
        if AppModel.isSnapshotRun {
            Snapshots.run(model: model)
            return
        }
        #endif
        model.openSettings = { [weak self] in self?.settingsWindow.show() }
        let statusBar = StatusBarController(model: model)
        self.statusBar = statusBar
        // Clicking a Parchi notification opens the box.
        model.notifications.onOpen = { [weak self, weak statusBar] isDigest in
            if isDigest { self?.model.showDigestOnNextOpen() }
            statusBar?.showPopover()
        }
        model.openBox = { [weak statusBar] in statusBar?.showPopover() }
    }
}
