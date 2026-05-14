import Foundation

struct RecentScript: Identifiable, Codable, Hashable {
    var id: String { contentHash }
    var title: String
    var contentHash: String
    var fileURL: URL?
    var lastOpenedAt: Date
    var lastCursor: StructuralCursor
}

struct ScriptLibrary: Codable, Hashable {
    var recents: [RecentScript] = []

    mutating func upsert(_ script: RecentScript) {
        recents.removeAll { $0.contentHash == script.contentHash }
        recents.insert(script, at: 0)
        if recents.count > 20 {
            recents = Array(recents.prefix(20))
        }
    }
}
