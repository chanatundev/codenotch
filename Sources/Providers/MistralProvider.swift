import Foundation

/// Reads the Mistral model catalog to show whether Codestral is available to
/// the key and how many models the account can see.
actor MistralProvider: UsageProvider {
    nonisolated let id = "mistral"
    nonisolated let displayName = "Mistral"
    nonisolated let glyph = ProviderGlyph.mistral

    private let endpoint = URL(string: "https://api.mistral.ai/v1/models")!
    private let session: URLSession

    init(session: URLSession? = nil) {
        self.session = session ?? URLSession(
            configuration: .ephemeral,
            delegate: ProviderAPINoRedirects(),
            delegateQueue: nil
        )
    }

    nonisolated var signInRoute: SignInRoute {
        .guidance(L10n.t("Paste a Mistral API key below, or export MISTRAL_API_KEY."))
    }

    nonisolated func account() -> ProviderAccount? {
        guard MistralCredentials.isPresent else { return nil }
        return ProviderAccount(
            label: nil,
            plan: "Mistral API",
            source: "Mistral API key",
            manageURL: URL(string: "https://console.mistral.ai/api-keys")
        )
    }

    nonisolated func signOut() async { MistralCredentials.delete() }
    nonisolated func forgetCachedCredential() {}

    func fetchSnapshot() async throws -> ProviderSnapshot {
        guard let key = MistralCredentials.load() else { throw UsageProviderError.needsAuth }

        var request = URLRequest(url: endpoint)
        request.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.timeoutInterval = 10

        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse else {
            throw UsageProviderError.badResponse(status: 0)
        }
        switch http.statusCode {
        case 401: throw UsageProviderError.needsAuth
        case 403: throw UsageProviderError.accessDenied
        case 429:
            throw UsageProviderError.rateLimited(
                retryAfter: http.value(forHTTPHeaderField: "Retry-After").flatMap(Double.init) ?? 60
            )
        default: break
        }
        guard (200..<300).contains(http.statusCode) else {
            throw UsageProviderError.badResponse(status: http.statusCode)
        }

        let windows = Self.parseModels(from: data)
        guard !windows.isEmpty else { throw UsageProviderError.badResponse(status: http.statusCode) }
        let codestralAvailable = windows.first(where: { $0.id == "codestral" })?.detail == "Available"
        return ProviderSnapshot(
            id: id,
            displayName: displayName,
            glyph: glyph,
            fidelity: .official,
            status: .ok,
            windows: windows,
            headlineID: codestralAvailable ? "codestral" : "models"
        )
    }

    static func parseModels(from data: Data) -> [LimitWindow] {
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let list = root["data"] as? [[String: Any]] else {
            return []
        }

        let modelIDs = list.compactMap { $0["id"] as? String }
        let hasCodestral = modelIDs.contains { $0.localizedCaseInsensitiveContains("codestral") }
        let codestralStatus = hasCodestral ? "Available" : "Not in this key's catalog"

        return [
            LimitWindow(
                id: "codestral",
                label: "Codestral",
                usedText: codestralStatus,
                detail: codestralStatus,
                prefersUsedText: true
            ),
            LimitWindow(
                id: "models",
                label: "Model catalog",
                usedText: "\(modelIDs.count) models",
                detail: "\(modelIDs.count) models"
            )
        ]
    }
}
