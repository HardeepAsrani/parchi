import AppKit
import ParchiCore
import SwiftUI

// The building blocks the box is made of, so every part looks the same:
// cards, section headings, item rows, pills and key hints.

// MARK: - Item types

extension ItemType {
    /// An SF Symbol (Apple's built-in icon set) for each kind of item.
    var symbol: String {
        switch self {
        case .task: "checkmark.circle"
        case .reminder: "bell.fill"
        case .event: "calendar"
        case .shopping: "cart.fill"
        case .note: "note.text"
        case .contact: "person.fill"
        case .idea: "lightbulb.fill"
        case .readLater: "book.fill"
        case .unknown: "questionmark"
        }
    }

    /// A colour per kind, so a list can be scanned at a glance.
    var tint: Color {
        switch self {
        case .task: .blue
        case .reminder: .orange
        case .event: .red
        case .shopping: .green
        case .note: .gray
        case .contact: .teal
        case .idea: .yellow
        case .readLater: .purple
        case .unknown: .gray
        }
    }
}

/// The type's symbol on a soft tinted square.
struct TypeIcon: View {
    let type: ItemType

    var body: some View {
        Image(systemName: type.symbol)
            .font(.system(size: 10, weight: .semibold))
            .foregroundStyle(type.tint)
            .frame(width: 22, height: 22)
            .background(type.tint.opacity(0.15), in: RoundedRectangle(cornerRadius: 6, style: .continuous))
    }
}

// MARK: - Dates

/// A short, friendly date: "Today 3:00 PM", "Tomorrow", "Fri 6:00 PM",
/// "15 Dec". Empty for items without a date.
func shortWhen(_ item: Item, now: Date = .now, calendar: Calendar = .current) -> String {
    guard let date = item.dueDate ?? item.remindAt else { return "" }
    let hasTime = item.dueDate == nil || item.dueHasTime
    let time = hasTime ? " " + date.formatted(date: .omitted, time: .shortened) : ""
    if calendar.isDateInToday(date) { return "Today" + time }
    if calendar.isDateInTomorrow(date) { return "Tomorrow" + time }
    if calendar.isDateInYesterday(date) { return "Yesterday" + time }
    let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: now), to: calendar.startOfDay(for: date)).day ?? 0
    if (2...6).contains(days) {
        return date.formatted(.dateTime.weekday(.abbreviated)) + time
    }
    let sameYear = calendar.component(.year, from: date) == calendar.component(.year, from: now)
    let day = sameYear
        ? date.formatted(.dateTime.day().month(.abbreviated))
        : date.formatted(.dateTime.day().month(.abbreviated).year())
    return day + time
}

// MARK: - Layout pieces

/// A rounded panel for one part of the box. A tint marks what it's about:
/// a question (accent), a check (orange), the morning digest (yellow).
struct Card<Content: View>: View {
    var tint: Color?
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            content
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            (tint ?? .primary).opacity(tint == nil ? 0.045 : 0.10),
            in: RoundedRectangle(cornerRadius: 10, style: .continuous)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder((tint ?? .primary).opacity(0.08))
        )
    }
}

/// A small uppercase heading, the same everywhere: "QUICK QUESTION".
struct SectionHeader<Trailing: View>: View {
    let title: String
    var systemImage: String?
    var tint: Color = .secondary
    @ViewBuilder var trailing: Trailing

    var body: some View {
        HStack(spacing: 5) {
            if let systemImage {
                Image(systemName: systemImage).foregroundStyle(tint)
            }
            Text(title.uppercased()).tracking(0.5)
            Spacer()
            trailing
        }
        .font(.caption.weight(.semibold))
        .foregroundStyle(.secondary)
    }
}

extension SectionHeader where Trailing == EmptyView {
    init(title: String, systemImage: String? = nil, tint: Color = .secondary) {
        self.init(title: title, systemImage: systemImage, tint: tint) { EmptyView() }
    }
}

/// A small coloured label, e.g. "Overdue".
struct Pill: View {
    let text: String
    let color: Color

    var body: some View {
        Text(text)
            .font(.caption2.weight(.semibold))
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .foregroundStyle(color)
            .background(color.opacity(0.15), in: Capsule())
    }
}

/// A keyboard key and what it does, for the footer: "↩ Add".
struct KeyHint: View {
    let key: String
    let label: String

    var body: some View {
        HStack(spacing: 4) {
            Text(key)
                .font(.caption2.weight(.medium))
                .padding(.horizontal, 4)
                .padding(.vertical, 1)
                .overlay(RoundedRectangle(cornerRadius: 4).strokeBorder(.tertiary))
            Text(label)
        }
    }
}

/// One item: its type icon, title and date (or an Overdue pill). Optional
/// small buttons go between title and date. Copyable on hover and right-click.
struct ItemRow<Accessory: View>: View {
    let item: Item
    var overdue = false
    @ViewBuilder var accessory: Accessory

    var body: some View {
        HStack(spacing: 10) {
            TypeIcon(type: item.type)
            Text(item.title)
                .font(.callout)
                .lineLimit(1)
                .truncationMode(.tail)
            accessory
            Spacer(minLength: 8)
            if overdue {
                Pill(text: "Overdue", color: .red)
            } else {
                Text(shortWhen(item))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
            }
        }
        .padding(.vertical, 1)
        .copyable(item)
    }
}

extension ItemRow where Accessory == EmptyView {
    init(item: Item, overdue: Bool = false) {
        self.init(item: item, overdue: overdue) { EmptyView() }
    }
}

// MARK: - Removing

/// Removes an item. Wrapped in a type that always compares equal, so SwiftUI
/// doesn't redraw every row each time the box updates (it can't compare
/// plain closures).
struct ItemRemover: Equatable {
    let remove: (Item) -> Void

    static func == (lhs: ItemRemover, rhs: ItemRemover) -> Bool { true }
}

extension EnvironmentValues {
    /// Set once on the box, so every row's right-click menu can offer Remove
    /// without passing the model down to each row.
    @Entry var removeItem: ItemRemover? = nil
}

// MARK: - Copying

/// Puts text on the clipboard, like ⌘C.
func copyToClipboard(_ text: String) {
    NSPasteboard.general.clearContents()
    NSPasteboard.general.setString(text, forType: .string)
}

extension Item {
    /// What a quick copy should give: the number, email or link if the item
    /// has one (that's usually what you want to paste), otherwise the title.
    var quickCopyText: String {
        entities.phones.first ?? entities.emails.first ?? entities.urls.first ?? enrichment?.contact ?? title
    }
}

extension View {
    /// Makes an item row copyable: a copy button appears on hover, and
    /// right-click offers every part of the item.
    func copyable(_ item: Item) -> some View {
        modifier(CopyableRow(item: item))
    }
}

private struct CopyableRow: ViewModifier {
    let item: Item
    @State private var hovering = false
    @State private var copied = false

    func body(content: Content) -> some View {
        content
            // On hover, a copy button floats over the end of the row (where
            // the date is), so rows keep their full width otherwise.
            .overlay(alignment: .trailing) {
                if hovering || copied {
                    Button {
                        copyToClipboard(item.quickCopyText)
                        copied = true
                        Task {
                            try? await Task.sleep(for: .seconds(1.2))
                            copied = false
                        }
                    } label: {
                        Label(copied ? "Copied" : "Copy", systemImage: copied ? "checkmark" : "doc.on.doc")
                            .font(.caption)
                            .foregroundStyle(copied ? Color.green : Color.accentColor)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 3)
                            .background(.regularMaterial, in: Capsule())
                    }
                    .buttonStyle(.plain)
                    .help("Copy \(item.quickCopyText)")
                }
            }
        .contentShape(Rectangle())
        .onHover { hovering = $0 }
        .contextMenu { CopyMenu(item: item) }
    }
}

/// The right-click menu on an item: copy its title, details, each number,
/// email, link, place or amount, and any drafted message or found link.
private struct CopyMenu: View {
    let item: Item
    @Environment(\.removeItem) private var removeItem

    var body: some View {
        Button("Copy “\(item.title)”") { copyToClipboard(item.title) }
        if let details = item.details {
            Button("Copy Details") { copyToClipboard(details) }
        }
        let values = item.entities.phones + item.entities.emails + item.entities.urls
            + item.entities.places + item.entities.amounts
        if !values.isEmpty {
            Divider()
            ForEach(values, id: \.self) { value in
                Button("Copy \(value)") { copyToClipboard(value) }
            }
        }
        if let enrichment = item.enrichment {
            if enrichment.draftText != nil || enrichment.contact != nil || !enrichment.links.isEmpty {
                Divider()
            }
            if let draft = enrichment.draftText {
                Button("Copy Drafted Message") { copyToClipboard(draft) }
            }
            if let contact = enrichment.contact, !values.contains(contact) {
                Button("Copy \(contact)") { copyToClipboard(contact) }
            }
            ForEach(enrichment.links) { link in
                Button("Copy Link (\(link.domain))") { copyToClipboard(link.url) }
            }
        }
        if let removeItem {
            Divider()
            Button("Remove", role: .destructive) { removeItem.remove(item) }
        }
    }
}

// MARK: - Photo

/// A small preview of the photo a capture came from. Click to open it.
struct PhotoThumbnail: View {
    let url: URL
    let open: () -> Void

    var body: some View {
        Button(action: open) {
            HStack(spacing: 10) {
                if let image = NSImage(contentsOf: url) {
                    Image(nsImage: image)
                        .resizable()
                        .scaledToFill()
                        .frame(width: 48, height: 48)
                        .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                }
                Label("Open photo", systemImage: "arrow.up.forward.square")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .buttonStyle(.plain)
        .help("Open the photo in Preview")
    }
}
