import Foundation
import Security

enum CredentialKey: String, CaseIterable {
    case deepgramAPIKey = "DEEPGRAM_API_KEY"
    case openAIAPIKey = "OPENAI_API_KEY"

    var keychainAccount: String { rawValue }
}

final class CredentialsStore {
    private let service = "com.erik.telefollower"

    func value(for key: CredentialKey) -> String? {
        if let stored = keychainValue(for: key), !stored.isEmpty {
            return stored
        }
        return ProcessInfo.processInfo.environment[key.rawValue].flatMap { $0.isEmpty ? nil : $0 }
    }

    func setValue(_ value: String, for key: CredentialKey) throws {
        let data = Data(value.utf8)
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: key.keychainAccount
        ]
        SecItemDelete(query as CFDictionary)
        guard !value.isEmpty else { return }
        var addQuery = query
        addQuery[kSecValueData as String] = data
        let status = SecItemAdd(addQuery as CFDictionary, nil)
        guard status == errSecSuccess else {
            throw NSError(domain: NSOSStatusErrorDomain, code: Int(status), userInfo: [
                NSLocalizedDescriptionKey: "Keychain write failed with status \(status)"
            ])
        }
    }

    private func keychainValue(for key: CredentialKey) -> String? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: key.keychainAccount,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]
        var item: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &item)
        guard status == errSecSuccess, let data = item as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }
}
