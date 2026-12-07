#if DEBUG
import AppKit
import SwiftUI

/// Debug builds only: `Parchi --snapshot <folder>` draws the box and each
/// Settings tab, in light and dark mode, to PNG files, then quits. It draws
/// off-screen, so it needs no Screen Recording permission. Used to check the
/// layout without clicking through the app.
enum Snapshots {
    static func run(model: AppModel) {
        let arguments = CommandLine.arguments
        guard let index = arguments.firstIndex(of: "--snapshot"), index + 1 < arguments.count else {
            print("Usage: Parchi --snapshot <folder>")
            exit(1)
        }
        let folder = URL(fileURLWithPath: arguments[index + 1], isDirectory: true)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)

        CaptureView.maxContentHeight = 3000
        // Light mode only: off-screen drawing doesn't pick up dark mode
        // reliably, so dark renders would be misleading.
        for dark in [false] {
            let mode = dark ? "dark" : "light"
            model.showSampleContent = false
            render(CaptureView(model: model, close: {}), to: folder.appending(path: "box-real-\(mode).png"), dark: dark)
            model.showSampleContent = true
            render(CaptureView(model: model, close: {}), to: folder.appending(path: "box-sample-\(mode).png"), dark: dark)
        }
        model.showSampleContent = false
        // How tall each tab's content really is: draw it very tall and find
        // the last row that isn't plain background.
        for tab in SettingsTab.allCases {
            let host = NSHostingView(rootView: tab.view(model: model).frame(width: SettingsTab.width, height: 1400))
            let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: SettingsTab.width, height: 1400), styleMask: [.borderless], backing: .buffered, defer: false)
            window.contentView = host
            RunLoop.main.run(until: .now.addingTimeInterval(0.4))
            host.layoutSubtreeIfNeeded()
            guard let rep = host.bitmapImageRepForCachingDisplay(in: host.bounds) else { continue }
            host.cacheDisplay(in: host.bounds, to: rep)
            let background = rep.colorAt(x: 2, y: rep.pixelsHigh - 2)
            var lastRow = 0
            for y in stride(from: rep.pixelsHigh - 1, through: 0, by: -1) {
                if (0..<rep.pixelsWide).contains(where: { x in rep.colorAt(x: x, y: y) != background }) { lastRow = y; break }
            }
            let points = CGFloat(lastRow) * host.bounds.height / CGFloat(rep.pixelsHigh)
            print("Content height \(tab.title): \(Int(points.rounded(.up)))")
        }

        // The real Settings window, one image per tab, toolbar included.
        let settings = SettingsWindowController(model: model)
        settings.show()
        for tab in SettingsTab.allCases {
            settings.select(tab)
            RunLoop.main.run(until: .now.addingTimeInterval(1.5))
            guard let window = settings.currentWindow, let frameView = window.contentView?.superview else { continue }
            print("Settings \(tab.title): \(Int(window.frame.width)) × \(Int(window.frame.height))")
            if let rep = frameView.bitmapImageRepForCachingDisplay(in: frameView.bounds) {
                frameView.cacheDisplay(in: frameView.bounds, to: rep)
                let name = tab.title.lowercased().replacingOccurrences(of: " & ", with: "-")
                try? rep.representation(using: .png, properties: [:])?.write(to: folder.appending(path: "settings-\(name).png"))
            }
        }
        settings.currentWindow?.orderOut(nil)
        // The menu bar icon, drawn large to check its shape.
        let glyph = Logo.menuBarImage()
        let big = NSImage(size: NSSize(width: 144, height: 144))
        big.lockFocus()
        NSColor.white.setFill()
        NSRect(x: 0, y: 0, width: 144, height: 144).fill()
        glyph.draw(in: NSRect(x: 0, y: 0, width: 144, height: 144))
        big.unlockFocus()
        if let tiff = big.tiffRepresentation, let rep = NSBitmapImageRep(data: tiff) {
            try? rep.representation(using: .png, properties: [:])?.write(to: folder.appending(path: "menubar-icon.png"))
        }
        print("Snapshots saved to \(folder.path)")
        exit(0)
    }

    /// Lays the view out in an off-screen window and draws it into a PNG.
    private static func render(_ view: some View, to url: URL, dark: Bool, maxHeight: CGFloat = 3000) {
        let appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
        // Drawing off-screen follows the app's appearance, not the window's.
        NSApp.appearance = appearance
        defer { NSApp.appearance = nil }
        let host = NSHostingView(rootView: view.environment(\.colorScheme, dark ? .dark : .light))
        host.appearance = appearance
        let window = NSWindow(contentRect: .zero, styleMask: [.borderless], backing: .buffered, defer: false)
        window.appearance = appearance
        window.backgroundColor = .windowBackgroundColor
        window.contentView = host
        // Let SwiftUI settle (layout, async state) before measuring.
        for _ in 0..<3 {
            RunLoop.main.run(until: .now.addingTimeInterval(0.15))
            let size = host.fittingSize
            window.setContentSize(NSSize(width: size.width, height: min(size.height, maxHeight)))
            host.layoutSubtreeIfNeeded()
        }
        guard let rep = host.bitmapImageRepForCachingDisplay(in: host.bounds) else { return }
        host.cacheDisplay(in: host.bounds, to: rep)
        // The view itself is transparent; put it on the window colour of the
        // chosen appearance, like the real popover.
        // System colours change with light and dark mode; turn the window
        // colour into a fixed one while the chosen appearance is active.
        var background = NSColor.white
        appearance?.performAsCurrentDrawingAppearance {
            background = NSColor.windowBackgroundColor.usingColorSpace(.sRGB) ?? .white
        }
        let image = NSImage(size: host.bounds.size)
        image.lockFocus()
        background.setFill()
        NSRect(origin: .zero, size: host.bounds.size).fill()
        rep.draw(in: NSRect(origin: .zero, size: host.bounds.size))
        image.unlockFocus()
        guard let tiff = image.tiffRepresentation, let out = NSBitmapImageRep(data: tiff) else { return }
        try? out.representation(using: .png, properties: [:])?.write(to: url)
    }
}
#endif
