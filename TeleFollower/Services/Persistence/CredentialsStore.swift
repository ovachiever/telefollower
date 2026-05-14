import Foundation

enum CredentialKey: String, CaseIterable {
    case deepgramAPIKey = "DEEPGRAM_API_KEY"
    case openAIAPIKey = "OPENAI_API_KEY"
}

final class CredentialsStore {
    private let fileURL: URL
    private var cachedValues: [String: String]?

    init(fileURL: URL = AppPaths.credentialsFile) {
        self.fileURL = fileURL
    }

    func value(for key: CredentialKey) -> String? {
        if let stored = localValues()[key.rawValue], !stored.isEmpty {
            return stored
        }
        if let environment = ProcessInfo.processInfo.environment[key.rawValue], !environment.isEmpty {
            return environment
        }
        return nil
    }

    func setValue(_ value: String, for key: CredentialKey) throws {
        var values = localValues()
        if value.isEmpty {
            values.removeValue(forKey: key.rawValue)
        } else {
            values[key.rawValue] = value
        }
        try saveLocalValues(values)
    }

    private func localValues() -> [String: String] {
        if let cachedValues {
            return cachedValues
        }
        guard let data = try? Data(contentsOf: fileURL),
              let decoded = try? JSONDecoder().decode(LocalCredentials.self, from: data) else {
            cachedValues = [:]
            return [:]
        }
        cachedValues = decoded.values
        return decoded.values
    }

    private func saveLocalValues(_ values: [String: String]) throws {
        cachedValues = values
        let payload = LocalCredentials(values: values)
        let data = try JSONEncoder().encode(payload)
        try data.write(to: fileURL, options: [.atomic])
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: fileURL.path)
    }

}

private struct LocalCredentials: Codable {
    var values: [String: String]
}
