import AppKit
import SwiftUI

/// Owns the menu bar icon and the popover with the capture box.
///
/// SwiftUI has `MenuBarExtra` for menu bar apps, but it can't be opened from
/// code, and the global hotkey needs exactly that. So this uses AppKit's
/// `NSStatusItem` (the icon) and `NSPopover` (the bubble under it), with the
/// SwiftUI capture view inside.
final class StatusBarController {
    private let statusItem: NSStatusItem
    private let popover = NSPopover()
    private let model: AppModel
    private var hotKey: HotKey?

    init(model: AppModel) {
        self.model = model
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        if let button = statusItem.button {
            button.image = Logo.menuBarImage()
            button.target = self
            button.action = #selector(iconClicked)
            // Hear right-clicks too, for the menu.
            button.sendAction(on: [.leftMouseUp, .rightMouseUp])
        }

        // `.transient` closes the popover when you click anywhere else.
        popover.behavior = .transient
        let hosting = NSHostingController(
            rootView: CaptureView(model: model, close: { [weak self] in self?.closePopover() })
        )
        // Let the popover grow and shrink with its content (e.g. a result).
        hosting.sizingOptions = [.preferredContentSize]
        popover.contentViewController = hosting

        // ⌃⌥Space opens the box from any app.
        hotKey = HotKey(keyCode: HotKey.spaceKey, modifiers: [.control, .option]) { [weak self] in
            self?.togglePopover()
        }
    }

    /// Left-click opens the box; right-click (or Control-click) shows a menu.
    @objc private func iconClicked() {
        let event = NSApp.currentEvent
        if event?.type == .rightMouseUp || event?.modifierFlags.contains(.control) == true {
            showMenu()
        } else {
            togglePopover()
        }
    }

    private func showMenu() {
        closePopover()
        let menu = NSMenu()
        // ⌃⌥Space shows on the right like any shortcut (it's the global
        // hotkey). As a key equivalent it takes no extra room, unlike a
        // subtitle line.
        let openItem = item("Open Parchi", symbol: "note.text", action: #selector(openFromMenu), key: " ")
        openItem.image = Logo.menuBarImage()
        openItem.keyEquivalentModifierMask = [.control, .option]
        menu.addItem(openItem)
        menu.addItem(item("Add Clipboard to Parchi", symbol: "doc.on.clipboard", action: #selector(addClipboard)))
        menu.addItem(.separator())
        menu.addItem(item("Settings…", symbol: "gearshape", action: #selector(openSettings), key: ","))
        menu.addItem(.separator())
        menu.addItem(item("Quit Parchi", symbol: "power", action: #selector(quit), key: "q"))
        // Show the menu under the icon, the standard way: attach it, click,
        // then detach so a left-click opens the box again.
        statusItem.menu = menu
        statusItem.button?.performClick(nil)
        statusItem.menu = nil
    }

    private func item(_ title: String, symbol: String, action: Selector, key: String = "") -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: key)
        item.target = self
        // An icon on every item, so they line up (macOS adds one to some
        // standard items, like Settings, by itself).
        item.image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)
        return item
    }

    @objc private func openFromMenu() { showPopover() }

    @objc private func openSettings() { model.openSettings?() }

    /// Adds whatever text is on the clipboard, without opening the box.
    @objc private func addClipboard() {
        guard let text = NSPasteboard.general.string(forType: .string)?.trimmingCharacters(in: .whitespacesAndNewlines),
              !text.isEmpty
        else {
            showPopover()
            model.status = .message("The clipboard has no text to add.")
            return
        }
        showPopover()
        model.submit(text, source: .paste)
    }

    @objc private func quit() { NSApp.terminate(nil) }

    @objc func togglePopover() {
        if popover.isShown {
            closePopover()
        } else {
            showPopover()
        }
    }

    /// Opens the box (also used when a notification is clicked).
    func showPopover() {
        guard let button = statusItem.button else { return }
        model.boxOpened()
        // A menu bar app isn't the active app, so without this the popover
        // opens but typing would still go to whichever app was in front.
        NSApp.activate()
        popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
        popover.contentViewController?.view.window?.makeKey()
    }

    private func closePopover() {
        popover.performClose(nil)
    }
}
