import AppKit
import ParchiCore
import SwiftUI

/// The legwork Parchi did for an item: a drafted message to copy, or links
/// and a price. Shown under a result, and when an overview row is opened.
struct EnrichmentView: View {
    let enrichment: Enrichment
    /// Looks up saved items by id, for "Based on: …".
    let item: (UUID) -> Item?

    var body: some View {
        switch enrichment.status {
        case .pending:
            HStack(spacing: 6) {
                ProgressView().controlSize(.small)
                Text(enrichment.kind == .draft ? "Drafting a message…" : "Looking it up…")
            }
            .font(.caption)
            .foregroundStyle(.secondary)

        case .failed:
            Text("Couldn't \(enrichment.kind == .draft ? "draft a message" : "look it up"). The item is saved as it is.")
                .font(.caption)
                .foregroundStyle(.secondary)

        case .done:
            VStack(alignment: .leading, spacing: 6) {
                switch enrichment.kind {
                case .draft: draft
                case .lookup: lookup
                }
            }
            .padding(10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 8))
        }
    }

    @ViewBuilder
    private var draft: some View {
        if let text = enrichment.draftText {
            HStack(alignment: .top) {
                Label("Draft", systemImage: "envelope").font(.caption.weight(.medium))
                Spacer()
                CopyButton(text: text)
            }
            Text(text)
                .font(.callout)
                .textSelection(.enabled)
        } else {
            Text("Nothing to draft for this one.").font(.caption).foregroundStyle(.secondary)
        }
        if let contact = enrichment.contact {
            HStack {
                Label(contact, systemImage: "person.crop.circle").font(.caption)
                CopyButton(text: contact)
            }
        }
        let sources = enrichment.relatedItemIds.compactMap(item)
        if !sources.isEmpty {
            Text("Based on: " + sources.map { "\($0.title), saved \($0.createdAt.formatted(.dateTime.day().month(.abbreviated)))" }.joined(separator: "; "))
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    @ViewBuilder
    private var lookup: some View {
        if let identified = enrichment.identified {
            Label(identified, systemImage: "magnifyingglass").font(.caption.weight(.medium))
        }
        ForEach(enrichment.links) { link in
            if let url = URL(string: link.url) {
                HStack(spacing: 4) {
                    Link(link.title, destination: url).lineLimit(1)
                    Text(link.domain).foregroundStyle(.secondary)
                }
                .font(.caption)
            }
        }
        if let price = enrichment.price {
            let checked = enrichment.checkedAt.map { ", checked \($0.formatted(.dateTime.day().month(.abbreviated)))" } ?? ""
            Text("About \(price)\(enrichment.priceSource.map { " at \($0)" } ?? "")\(checked). Prices change; check before buying.")
                .font(.caption)
                .foregroundStyle(.secondary)
        } else {
            Text("No price found.").font(.caption).foregroundStyle(.secondary)
        }
    }
}

/// Copies text to the clipboard, and says so for a moment.
struct CopyButton: View {
    let text: String
    @State private var copied = false

    var body: some View {
        Button(copied ? "Copied" : "Copy") {
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(text, forType: .string)
            copied = true
            Task {
                try? await Task.sleep(for: .seconds(1.5))
                copied = false
            }
        }
        .buttonStyle(.link)
        .font(.caption)
    }
}
