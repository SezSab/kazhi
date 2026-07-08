import Foundation

/// Пази последните диктовки локално (~/Library/Application Support/Kazhi/history.json).
@MainActor
final class HistoryStore: ObservableObject {
    static let shared = HistoryStore()

    struct Entry: Identifiable, Codable {
        let id: UUID
        let date: Date
        let text: String
        let language: String?
        let duration: TimeInterval
    }

    @Published private(set) var entries: [Entry] = []
    private let maxEntries = 100

    private var fileURL: URL {
        let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Kazhi", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("history.json")
    }

    private init() {
        if let data = try? Data(contentsOf: fileURL),
           let decoded = try? JSONDecoder().decode([Entry].self, from: data) {
            entries = decoded
        }
    }

    func add(text: String, language: String?, duration: TimeInterval) {
        entries.insert(Entry(id: UUID(), date: Date(), text: text,
                             language: language, duration: duration), at: 0)
        if entries.count > maxEntries { entries.removeLast(entries.count - maxEntries) }
        save()
    }

    func delete(_ entry: Entry) {
        entries.removeAll { $0.id == entry.id }
        save()
    }

    func clear() {
        entries = []
        save()
    }

    private func save() {
        if let data = try? JSONEncoder().encode(entries) {
            try? data.write(to: fileURL)
        }
    }
}
