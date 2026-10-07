import Foundation

/// A key entered in Settings belongs to Codenotch; API keys exported by the
/// user's shell take precedence, as they do for the vendor CLIs.
enum ProviderAPIKeyStore {
    private static let account = "codenotch"

    static func load(service: String, environmentNames: [String],
                     environment: [String: String] = ProcessInfo.processInfo.environment) -> String? {
        for name in environmentNames {
            if let value = environment[name]?.trimmingCharacters(in: .whitespacesAndNewlines),
               !value.isEmpty {
                return value
            }
        }
        return KeychainItem.read(service: service, account: account)
    }

    static func isPresent(service: String, environmentNames: [String],
                          environment: [String: String] = ProcessInfo.processInfo.environment) -> Bool {
        if environmentNames.contains(where: { name in
            guard let value = environment[name]?.trimmingCharacters(in: .whitespacesAndNewlines) else {
                return false
            }
            return !value.isEmpty
        }) {
            return true
        }
        return KeychainItem.modifiedAt(service: service, account: account) != nil
    }

    static func isStored(service: String) -> Bool {
        KeychainItem.modifiedAt(service: service, account: account) != nil
    }

    static func store(_ value: String, service: String) -> Bool {
        let value = value.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !value.isEmpty else { return false }
        return KeychainItem.store(service: service, account: account, value: value)
    }

    @discardableResult
    static func delete(service: String) -> Bool {
        KeychainItem.delete(service: service, account: account)
    }
}

enum GroqCredentials {
    static let service = "groq-api-key"
    static let environmentNames = ["GROQ_API_KEY"]

    static func load() -> String? {
        ProviderAPIKeyStore.load(service: service, environmentNames: environmentNames)
    }

    static var isPresent: Bool {
        ProviderAPIKeyStore.isPresent(service: service, environmentNames: environmentNames)
    }

    static var isStored: Bool { ProviderAPIKeyStore.isStored(service: service) }

    static func store(_ key: String) -> Bool {
        ProviderAPIKeyStore.store(key, service: service)
    }

    @discardableResult
    static func delete() -> Bool { ProviderAPIKeyStore.delete(service: service) }
}

enum MistralCredentials {
    static let service = "mistral-api-key"
    static let environmentNames = ["MISTRAL_API_KEY", "CODESTRAL_API_KEY"]

    static func load() -> String? {
        ProviderAPIKeyStore.load(service: service, environmentNames: environmentNames)
    }

    static var isPresent: Bool {
        ProviderAPIKeyStore.isPresent(service: service, environmentNames: environmentNames)
    }

    static var isStored: Bool { ProviderAPIKeyStore.isStored(service: service) }

    static func store(_ key: String) -> Bool {
        ProviderAPIKeyStore.store(key, service: service)
    }

    @discardableResult
    static func delete() -> Bool { ProviderAPIKeyStore.delete(service: service) }
}
