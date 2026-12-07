import AppKit
import Foundation

/// Made-up photos for the Settings → Demo buttons, drawn on the fly so the
/// demo doesn't depend on files on disk.
enum DemoImages {
    /// A parking ticket with a fine and a payment deadline 12 days from now.
    static func parkingTicket() throws -> URL {
        let deadline = Calendar.current.date(byAdding: .day, value: 12, to: .now) ?? .now
        let issued = Calendar.current.date(byAdding: .day, value: -2, to: .now) ?? .now
        let day = Date.FormatStyle().day(.twoDigits).month(.twoDigits).year()
        let text = """
        PENALTY CHARGE NOTICE
        City Council Parking Services
        PCN number: CC48213977
        Vehicle registration: AB12 CDE
        Date of contravention: \(issued.formatted(day))
        Amount due: £70
        Reduced to £35 if paid by \(deadline.formatted(day))
        Pay online at citycouncil.example/pay
        """
        return try render(text, size: NSSize(width: 900, height: 520), name: "parking-ticket")
    }

    /// A book cover, for "remind me to buy this from Amazon".
    static func bookCover() throws -> URL {
        let text = """
        PROJECT
        HAIL MARY

        A NOVEL

        ANDY WEIR
        Author of The Martian
        """
        return try render(text, size: NSSize(width: 600, height: 900), name: "book-cover", fontSize: 54, background: .black, color: .white)
    }

    private static func render(
        _ text: String, size: NSSize, name: String, fontSize: CGFloat = 34,
        background: NSColor = .white, color: NSColor = .black
    ) throws -> URL {
        let image = NSImage(size: size)
        image.lockFocus()
        background.setFill()
        NSRect(origin: .zero, size: size).fill()
        (text as NSString).draw(
            in: NSRect(x: 40, y: 40, width: size.width - 80, height: size.height - 80),
            withAttributes: [.font: NSFont.boldSystemFont(ofSize: fontSize), .foregroundColor: color]
        )
        image.unlockFocus()
        guard let tiff = image.tiffRepresentation,
              let png = NSBitmapImageRep(data: tiff)?.representation(using: .png, properties: [:])
        else { throw CocoaError(.fileWriteUnknown) }
        let url = FileManager.default.temporaryDirectory.appending(path: "\(name)-\(UUID().uuidString).png")
        try png.write(to: url)
        return url
    }
}
