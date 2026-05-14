import Foundation

final class ScriptCacheStore {
    private let decoder: JSONDecoder
    private let encoder: JSONEncoder

    init() {
        decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
    }

    func cachedScript(for hash: String) -> StructuralScript? {
        let url = cacheURL(for: hash)
        guard let data = try? Data(contentsOf: url) else { return nil }
        return try? decoder.decode(StructuralScript.self, from: data)
    }

    func save(_ script: StructuralScript) throws {
        let url = cacheURL(for: script.contentHash)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try encoder.encode(script).write(to: url, options: [.atomic])
    }

    private func cacheURL(for hash: String) -> URL {
        AppPaths.cacheDirectory.appendingPathComponent("\(hash).json")
    }
}
