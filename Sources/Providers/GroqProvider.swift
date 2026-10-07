import Foundation

/// Reads Groq's current rate-limit headers from its documented model-list
/// endpoint. The request itself does not spend model tokens.
actor GroqProvider: UsageProvider {
    nonisolated let id = "groq"
    nonisolated let displayName = "Groq"
    nonisolated let glyph = ProviderGlyph.groq

    private let endpoint = URL(string: "https://api.groq.com/openai/v1/models")!
    private let session: URLSession

    init(session: URLSession? = nil) {
        self.session = session ?? URLSession(
            configuration: .ephemeral,
            delegate: ProviderAPINoRedirects(),
            delegateQueue: nil
        )
    }

    nonisolated var signInRoute: SignInRoute {
        .guidance(L10n.t("Paste a Groq API key below, or export GROQ_API_KEY in your shell."))
    }

    nonisolated func account() -> ProviderAccount? {
        guard GroqCredentials.isPresent else { return nil }
        return ProviderAccount(
            label: nil,
            plan: nil,
            source: "Groq API key",
            manageURL: URL(string: "https://console.groq.com/keys")
        )
    }

    nonisolated func signOut() async { GroqCredentials.delete() }
    nonisolated func forgetCachedCredential() {}

    func fetchSnapshot() async throws -> ProviderSnapshot {
        guard let key = GroqCredentials.load() else { throw UsageProviderError.needsAuth }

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

        let windows = Self.parseResponse(data: data, headers: http.allHeaderFields)
        guard !windows.isEmpty else { throw UsageProviderError.badResponse(status: http.statusCode) }
        return ProviderSnapshot(
            id: id, displayName: displayName, glyph: glyph,
            fidelity: .official, status: .ok, windows: windows,
            headlineID: windows.first?.id
        )
    }

    static func parseResponse(data: Data, headers: [AnyHashable: Any], now: Date = Date()) -> [LimitWindow] {
        var windows: [LimitWindow] = []
        let normalized = Dictionary(
            headers.compactMap { key, value -> (String, String)? in
                guard let key = key as? String else { return nil }
                return (key.lowercased(), String(describing: value))
            },
            uniquingKeysWith: { _, latest in latest }
        )

        if let limit = normalized["x-ratelimit-limit-requests"].flatMap(Double.init), limit > 0,
           let remaining = normalized["x-ratelimit-remaining-requests"].flatMap(Double.init) {
            windows.append(Self.window(
                id: "requests", label: "Requests / day", limit: limit, remaining: remaining,
                reset: normalized["x-ratelimit-reset-requests"], minutes: 1440, now: now
            ))
        }
        if let limit = normalized["x-ratelimit-limit-tokens"].flatMap(Double.init), limit > 0,
           let remaining = normalized["x-ratelimit-remaining-tokens"].flatMap(Double.init) {
            windows.append(Self.window(
                id: "tokens", label: "Tokens / min", limit: limit, remaining: remaining,
                reset: normalized["x-ratelimit-reset-tokens"], minutes: 1, now: now
            ))
        }

        if windows.isEmpty,
           let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
           let models = root["data"] as? [[String: Any]] {
            windows.append(LimitWindow(
                id: "models", label: "Groq models", usedText: "Ready",
                detail: "\(models.count) models available", prefersUsedText: true
            ))
        }
        return windows
    }

    private static func window(id: String, label: String, limit: Double, remaining: Double,
                               reset: String?, minutes: Int, now: Date) -> LimitWindow {
        let safeRemaining = max(0, min(limit, remaining))
        let used = (limit - safeRemaining) / limit
        let resetsAt = reset.flatMap { resetDate($0, now: now) }
        return LimitWindow(
            id: id, label: label, usedFraction: used,
            remaining: Int(safeRemaining.rounded()), resetsAt: resetsAt,
            duration: TimeInterval(minutes * 60),
            detail: "\(Int(safeRemaining.rounded())) of \(Int(limit.rounded())) remaining"
        )
    }

    /// Groq uses compound durations such as `2m59.56s` in reset headers.
    private static func resetDate(_ value: String, now: Date) -> Date? {
        let expression = try? NSRegularExpression(pattern: #"(\d+(?:\.\d+)?)(ms|h|m|s)"#)
        let nsValue = value as NSString
        let matches = expression?.matches(in: value, range: NSRange(location: 0, length: nsValue.length)) ?? []
        guard !matches.isEmpty else { return nil }
        var seconds = 0.0
        for match in matches {
            guard let amount = Double(nsValue.substring(with: match.range(at: 1))) else { return nil }
            switch nsValue.substring(with: match.range(at: 2)) {
            case "ms": seconds += amount / 1000
            case "s": seconds += amount
            case "m": seconds += amount * 60
            case "h": seconds += amount * 3600
            default: break
            }
        }
        return seconds > 0 ? now.addingTimeInterval(seconds) : nil
    }
}

/// A fixed vendor endpoint does not need redirects, and must not send an API
/// key to a second host if the service ever changes its routing.
final class ProviderAPINoRedirects: NSObject, URLSessionTaskDelegate {
    func urlSession(_ session: URLSession, task: URLSessionTask,
                    willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest,
                    completionHandler: @escaping (URLRequest?) -> Void) {
        completionHandler(nil)
    }
}
