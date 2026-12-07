import Foundation
import SwiftData

/// Reads and writes captures and items. Everything goes through here, so the
/// rest of the app only deals with the plain `Capture` and `Item` structs.
///
/// `@MainActor`: a SwiftData `ModelContext` must be used from one thread. The
/// app's UI runs on the main thread, so the store lives there too.
@MainActor
public final class ParchiStore {
    public let container: ModelContainer
    private var context: ModelContext { container.mainContext }

    public init(container: ModelContainer) {
        self.container = container
    }

    /// The database file: `~/Library/Application Support/Parchi/Parchi.store`.
    /// Pass `inMemory: true` in tests, so nothing touches the disk.
    public static func makeContainer(inMemory: Bool = false) throws -> ModelContainer {
        let schema = Schema([StoredCapture.self, StoredItem.self])
        if inMemory {
            return try ModelContainer(for: schema, configurations: ModelConfiguration(isStoredInMemoryOnly: true))
        }
        let folder = URL.applicationSupportDirectory.appending(path: "Parchi", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let configuration = ModelConfiguration(schema: schema, url: folder.appending(path: "Parchi.store"))
        return try ModelContainer(for: schema, configurations: configuration)
    }

    // MARK: - Captures

    public func add(_ capture: Capture) throws {
        context.insert(StoredCapture(capture))
        try context.save()
    }

    public func update(_ capture: Capture) throws {
        guard let stored = try storedCapture(capture.id) else { return }
        stored.update(from: capture)
        try context.save()
    }

    public func capture(_ id: UUID) throws -> Capture? {
        try storedCapture(id)?.capture
    }

    /// Captures saved but not processed yet (offline, no key, API down).
    public func pendingCaptures() throws -> [Capture] {
        let processing = CaptureStatus.processing.rawValue
        let descriptor = FetchDescriptor<StoredCapture>(
            predicate: #Predicate { $0.statusRaw == processing },
            sortBy: [SortDescriptor(\.createdAt)]
        )
        return try context.fetch(descriptor).map(\.capture)
    }

    /// The photo kept for each photo capture, by capture id, so items made
    /// from a photo can show it.
    public func photoPaths() throws -> [UUID: String] {
        let descriptor = FetchDescriptor<StoredCapture>(predicate: #Predicate { $0.attachmentPath != nil })
        return Dictionary(
            try context.fetch(descriptor).compactMap { capture in capture.attachmentPath.map { (capture.id, $0) } },
            uniquingKeysWith: { _, last in last }
        )
    }

    // MARK: - Items

    public func items() throws -> [Item] {
        try context.fetch(FetchDescriptor<StoredItem>(sortBy: [SortDescriptor(\.createdAt)])).map(\.item)
    }

    public func openItems() throws -> [Item] {
        let open = ItemState.open.rawValue
        let descriptor = FetchDescriptor<StoredItem>(
            predicate: #Predicate { $0.stateRaw == open },
            sortBy: [SortDescriptor(\.createdAt)]
        )
        return try context.fetch(descriptor).map(\.item)
    }

    public func add(_ items: [Item]) throws {
        items.forEach { context.insert(StoredItem($0)) }
        try context.save()
    }

    public func update(_ items: [Item]) throws {
        for item in items {
            try storedItem(item.id)?.update(from: item)
        }
        try context.save()
    }

    public func deleteItems(_ ids: [UUID]) throws {
        for id in ids {
            if let stored = try storedItem(id) { context.delete(stored) }
        }
        try context.save()
    }

    // MARK: - Clearing

    /// Deletes every capture and item. Used by "Clear everything".
    public func deleteAll() throws {
        try context.delete(model: StoredItem.self)
        try context.delete(model: StoredCapture.self)
        try context.save()
    }

    // MARK: - Lookups

    private func storedCapture(_ id: UUID) throws -> StoredCapture? {
        var descriptor = FetchDescriptor<StoredCapture>(predicate: #Predicate { $0.id == id })
        descriptor.fetchLimit = 1
        return try context.fetch(descriptor).first
    }

    private func storedItem(_ id: UUID) throws -> StoredItem? {
        var descriptor = FetchDescriptor<StoredItem>(predicate: #Predicate { $0.id == id })
        descriptor.fetchLimit = 1
        return try context.fetch(descriptor).first
    }
}
