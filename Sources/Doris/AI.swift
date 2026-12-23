import Foundation
import Security

// MARK: - Settings keys

/// Settings that live in UserDefaults (Settings window). API keys are in the Keychain instead.
enum AppSettings {
    static let noteFontSizeKey = "noteFontSize"
    static let defaultNoteFontSize = 14.0
    static let defaultLayoutKey = "defaultLayout"   // "list" or "board"
    static let aiProviderKey = "aiProvider"          // "", "claude" or "openai"

    static var noteFontSize: CGFloat {
        let value = UserDefaults.standard.double(forKey: noteFontSizeKey)
        return CGFloat(value == 0 ? defaultNoteFontSize : min(max(value, 11), 24))
    }
}

// MARK: - Providers

enum AIProvider: String, CaseIterable, Identifiable {
    case claude, openai

    var id: String { rawValue }
    var name: String { self == .claude ? "Claude" : "ChatGPT" }
    var company: String { self == .claude ? "Anthropic" : "OpenAI" }
    var defaultModel: String { self == .claude ? "claude-opus-5-5" : "gpt-5" }
    var keyPlaceholder: String { self == .claude ? "sk-ant-…" : "sk-…" }
    var keyPage: URL {
        URL(string: self == .claude ? "https://platform.claude.com/settings/keys"
                                    : "https://platform.openai.com/api-keys")!
    }
    var modelKey: String { "aiModel.\(rawValue)" }

    /// The model chosen in Settings, or the default.
    var model: String {
        let saved = UserDefaults.standard.string(forKey: modelKey)?.trimmingCharacters(in: .whitespaces) ?? ""
        return saved.isEmpty ? defaultModel : saved
    }

    /// The provider picked in Settings → AI, if any.
    static var selected: AIProvider? {
        UserDefaults.standard.string(forKey: AppSettings.aiProviderKey).flatMap(AIProvider.init(rawValue:))
    }
}

// MARK: - Keychain

/// API keys are kept in the login keychain, never in Doris's settings or data file.
enum Keychain {
    private static let service = "Doris AI"

    static func read(_ account: String) -> String? {
        let query: [String: Any] = [kSecClass as String: kSecClassGenericPassword,
                                    kSecAttrService as String: service,
                                    kSecAttrAccount as String: account,
                                    kSecReturnData as String: true,
                                    kSecMatchLimit as String: kSecMatchLimitOne]
        var result: AnyObject?
        guard SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess,
              let data = result as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }

    /// Saves the value, or removes it when empty.
    @discardableResult
    static func save(_ value: String, for account: String) -> Bool {
        let base: [String: Any] = [kSecClass as String: kSecClassGenericPassword,
                                   kSecAttrService as String: service,
                                   kSecAttrAccount as String: account]
        SecItemDelete(base as CFDictionary)
        guard !value.isEmpty else { return true }
        var item = base
        item[kSecValueData as String] = Data(value.utf8)
        item[kSecAttrLabel as String] = "Doris – \(account) API key"
        return SecItemAdd(item as CFDictionary, nil) == errSecSuccess
    }
}

/// The API keys, read from the Keychain once (reading can ask for the Mac's password after
/// Doris is rebuilt) and kept in memory while Doris runs.
@MainActor
final class AIKeys: ObservableObject {
    static let shared = AIKeys()
    @Published private var cache: [AIProvider: String] = [:]
    private var loaded: Set<AIProvider> = []

    func key(for provider: AIProvider) -> String {
        if !loaded.contains(provider) {
            loaded.insert(provider)
            cache[provider] = Keychain.read(provider.rawValue) ?? ""
        }
        return cache[provider] ?? ""
    }

    func hasKey(_ provider: AIProvider) -> Bool { !key(for: provider).isEmpty }

    func set(_ value: String, for provider: AIProvider) -> Bool {
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        guard Keychain.save(trimmed, for: provider.rawValue) else { return false }
        loaded.insert(provider)
        cache[provider] = trimmed
        return true
    }
}

// MARK: - Talking to the APIs

struct ChatTurn {
    enum Role: String { case user, assistant }
    let role: Role
    let text: String
}

enum AIError: LocalizedError {
    case noKey(AIProvider)
    case http(Int, String)
    case refused
    case badResponse

    var errorDescription: String? {
        switch self {
        case .noKey(let p): return "Add your \(p.company) API key in Settings → AI."
        case .http(let code, let message):
            switch code {
            case 401: return "The API key wasn't accepted. Check it in Settings → AI. (\(message))"
            case 404: return "That model wasn't found. Pick another in Settings → AI. (\(message))"
            case 429: return "Too many requests or out of credit. Try again shortly. (\(message))"
            default: return "The service returned an error \(code): \(message)"
            }
        case .refused: return "The model declined to answer this one."
        case .badResponse: return "The reply couldn't be read."
        }
    }
}

enum AIClient {
    private static let anthropicVersion = "2026-10-21"

    /// Models that take an effort setting, and those that can hand a declined request to another model.
    private static let effortModels = ["claude-opus-5", "claude-sonnet-5", "claude-haiku-5", "claude-fable-5",
                                       "claude-mythos-5", "claude-opus-4-8", "claude-opus-4-7", "claude-opus-4-6",
                                       "claude-sonnet-4-6"]
    private static let fallbackModels: Set = ["claude-opus-5-5", "claude-opus-5", "claude-sonnet-5-5",
                                              "claude-fable-5-1", "claude-fable-5-2"]

    /// Streams the reply's text as it's written.
    static func stream(provider: AIProvider, model: String, key: String,
                       system: String, turns: [ChatTurn]) -> AsyncThrowingStream<String, Error> {
        AsyncThrowingStream { continuation in
            let task = Task {
                do {
                    let request = provider == .claude
                        ? try claudeRequest(model: model, key: key, system: system, turns: turns)
                        : try openAIRequest(model: model, key: key, system: system, turns: turns)
                    let (bytes, response) = try await URLSession.shared.bytes(for: request)
                    let status = (response as? HTTPURLResponse)?.statusCode ?? 0
                    guard status == 200 else {
                        var body = ""
                        for try await line in bytes.lines { body += line }
                        throw AIError.http(status, errorMessage(in: Data(body.utf8)) ?? body)
                    }
                    for try await line in bytes.lines {
                        try Task.checkCancellation()
                        guard line.hasPrefix("data:") else { continue }
                        let payload = line.dropFirst(5).trimmingCharacters(in: .whitespaces)
                        if payload == "[DONE]" { break }
                        guard let json = try? JSONSerialization.jsonObject(with: Data(payload.utf8)) as? [String: Any]
                        else { continue }
                        if let text = provider == .claude ? try claudeText(json) : try openAIText(json) {
                            continuation.yield(text)
                        }
                    }
                    continuation.finish()
                } catch {
                    continuation.finish(throwing: error)
                }
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }

    private static func claudeRequest(model: String, key: String, system: String, turns: [ChatTurn]) throws -> URLRequest {
        var body: [String: Any] = [
            "model": model,
            "max_tokens": 64000,
            "stream": true,
            "system": system,
            "messages": turns.map { ["role": $0.role.rawValue, "content": $0.text] },
            "cache_control": ["type": "ephemeral"],
        ]
        if effortModels.contains(where: model.hasPrefix) {
            body["output_config"] = ["effort": "medium"]
        }
        var request = URLRequest(url: URL(string: "https://api.anthropic.com/v1/messages")!)
        if fallbackModels.contains(model) {
            // If a safety check declines the request, the API retries it on a suitable model.
            body["fallbacks"] = "default"
            request.setValue("server-side-fallback-2026-07-01", forHTTPHeaderField: "anthropic-beta")
        }
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "content-type")
        request.setValue(key, forHTTPHeaderField: "x-api-key")
        request.setValue(anthropicVersion, forHTTPHeaderField: "anthropic-version")
        request.httpBody = try JSONSerialization.data(withJSONObject: body)
        request.timeoutInterval = 600
        return request
    }

    private static func openAIRequest(model: String, key: String, system: String, turns: [ChatTurn]) throws -> URLRequest {
        let messages = [["role": "system", "content": system]]
            + turns.map { ["role": $0.role.rawValue, "content": $0.text] }
        let body: [String: Any] = ["model": model, "stream": true, "messages": messages]
        var request = URLRequest(url: URL(string: "https://api.openai.com/v1/chat/completions")!)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "content-type")
        request.setValue("Bearer \(key)", forHTTPHeaderField: "authorization")
        request.httpBody = try JSONSerialization.data(withJSONObject: body)
        request.timeoutInterval = 600
        return request
    }

    /// Claude's stream: text arrives in content_block_delta events; other blocks (thinking,
    /// fallback markers) are skipped.
    private static func claudeText(_ json: [String: Any]) throws -> String? {
        switch json["type"] as? String {
        case "content_block_delta":
            guard let delta = json["delta"] as? [String: Any], delta["type"] as? String == "text_delta" else { return nil }
            return delta["text"] as? String
        case "message_delta":
            if let delta = json["delta"] as? [String: Any], delta["stop_reason"] as? String == "refusal" {
                throw AIError.refused
            }
            return nil
        case "error":
            let error = json["error"] as? [String: Any]
            throw AIError.http(0, error?["message"] as? String ?? "Unknown error")
        default:
            return nil
        }
    }

    private static func openAIText(_ json: [String: Any]) throws -> String? {
        if let error = json["error"] as? [String: Any] {
            throw AIError.http(0, error["message"] as? String ?? "Unknown error")
        }
        guard let choice = (json["choices"] as? [[String: Any]])?.first,
              let delta = choice["delta"] as? [String: Any] else { return nil }
        if delta["refusal"] as? String != nil { throw AIError.refused }
        return delta["content"] as? String
    }

    private static func errorMessage(in data: Data) -> String? {
        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let error = json["error"] as? [String: Any] else { return nil }
        return error["message"] as? String
    }

    /// The models the key can use, newest first. Doubles as a check that the key works.
    static func models(provider: AIProvider, key: String) async throws -> [String] {
        var request: URLRequest
        if provider == .claude {
            request = URLRequest(url: URL(string: "https://api.anthropic.com/v1/models?limit=100")!)
            request.setValue(key, forHTTPHeaderField: "x-api-key")
            request.setValue(anthropicVersion, forHTTPHeaderField: "anthropic-version")
        } else {
            request = URLRequest(url: URL(string: "https://api.openai.com/v1/models")!)
            request.setValue("Bearer \(key)", forHTTPHeaderField: "authorization")
        }
        request.timeoutInterval = 30
        let (data, response) = try await URLSession.shared.data(for: request)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard status == 200 else { throw AIError.http(status, errorMessage(in: data) ?? "") }
        guard let json = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let list = json["data"] as? [[String: Any]] else { throw AIError.badResponse }
        if provider == .claude {
            return list.compactMap { $0["id"] as? String }   // already newest first
        }
        // OpenAI lists every kind of model; keep the chat ones.
        let skip = ["audio", "realtime", "tts", "transcribe", "image", "embedding", "search", "moderation",
                    "instruct", "codex", "dall-e", "whisper", "babbage", "davinci"]
        return list
            .compactMap { item -> (String, Double)? in
                guard let id = item["id"] as? String else { return nil }
                return (id, item["created"] as? Double ?? 0)
            }
            .filter { id, _ in
                (id.hasPrefix("gpt-") || id.hasPrefix("o1") || id.hasPrefix("o3") || id.hasPrefix("o4"))
                    && !skip.contains(where: id.contains)
            }
            .sorted { $0.1 > $1.1 }
            .map(\.0)
    }
}
