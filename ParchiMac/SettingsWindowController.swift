import AppKit
import SwiftUI

/// Parchi's Settings window, built the standard Mac way: tabs as icons in the
/// toolbar (like System Settings' older panes, Safari or Mail), and the window
/// resizing to fit each tab.
///
/// AppKit's `NSTabViewController` makes the toolbar tabs; each tab's content
/// is a SwiftUI view. The window floats above other apps' windows until you
/// close it: Parchi has no Dock icon, so once Settings dropped behind another
/// app there'd be no easy way back to it.
final class SettingsWindowController {
    private var window: NSWindow?
    private let model: AppModel

    init(model: AppModel) {
        self.model = model
    }

    /// The window, for snapshots and checks.
    var currentWindow: NSWindow? { window }

    func show() {
        if window == nil {
            let tabs = NSTabViewController()
            tabs.tabStyle = .toolbar
            // Switch instantly while the window resizes; a fade made the new
            // tab flash in.
            tabs.transitionOptions = [.allowUserInteraction]
            for tab in SettingsTab.allCases {
                let hosting = NSHostingController(
                    rootView: tab.view(model: model).frame(width: SettingsTab.width, height: tab.height)
                )
                // Tell the tab controller each tab's size, so the window fits it.
                hosting.sizingOptions = [.preferredContentSize]
                // The window shows the selected tab's title.
                hosting.title = tab.title
                let item = NSTabViewItem(viewController: hosting)
                item.label = tab.title
                item.image = NSImage(systemSymbolName: tab.symbol, accessibilityDescription: tab.title)
                tabs.addTabViewItem(item)
            }

            // Build every tab now, so a tab never draws for the first time
            // while you watch.
            for item in tabs.tabViewItems {
                item.viewController?.view.layoutSubtreeIfNeeded()
            }

            let window = NSWindow(contentViewController: tabs)
            window.styleMask = [.titled, .closable, .miniaturizable]
            window.toolbarStyle = .preference
            // Stay above other apps' windows until closed with the close
            // button (or ⌘W), even when you click elsewhere.
            window.level = .floating
            window.hidesOnDeactivate = false
            // Reuse the same window (and its tab) each time.
            window.isReleasedWhenClosed = false
            window.center()
            self.window = window
        }
        NSApp.activate()
        window?.makeKeyAndOrderFront(nil)
    }

    /// Switches to a tab (for snapshots).
    func select(_ tab: SettingsTab) {
        guard let tabs = window?.contentViewController as? NSTabViewController,
              let index = SettingsTab.allCases.firstIndex(of: tab)
        else { return }
        tabs.selectedTabViewItemIndex = index
    }
}

/// Fallback for ⌘, (the standard Settings shortcut): opens Parchi's own
/// Settings window, and closes the empty standard one.
struct SettingsRedirect: View {
    let open: () -> Void

    var body: some View {
        Color.clear
            .frame(width: 1, height: 1)
            .onAppear {
                open()
                DispatchQueue.main.async {
                    NSApp.windows.first { $0.identifier?.rawValue.contains("Settings") == true && !($0.contentViewController is NSTabViewController) }?.close()
                }
            }
    }
}
