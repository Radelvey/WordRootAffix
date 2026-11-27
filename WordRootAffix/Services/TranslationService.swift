import Foundation
import Observation

// MARK: - 设置键

enum SettingsKey {
    static let aiEnabled = "aiEnabled"
    static let baseURL = "aiBaseURL"
    static let model = "aiModel"
    static let targetLanguage = "targetLanguage"
    static let fontScale = "fontScale"
    static let displayMode = "displayMode"
}

// MARK: - 目标语言

struct LanguageOption: Identifiable, Hashable {
    let code: String
    let displayName: String
    let englishName: String
    var id: String { code }

    static let all: [LanguageOption] = [
        LanguageOption(code: "zh-Hans", displayName: "简体中文", englishName: "Simplified Chinese"),
        LanguageOption(code: "zh-Hant", displayName: "繁體中文", englishName: "Traditional Chinese"),
        LanguageOption(code: "ja", displayName: "日本語", englishName: "Japanese"),
        LanguageOption(code: "ko", displayName: "한국어", englishName: "Korean"),
        LanguageOption(code: "es", displayName: "Español", englishName: "Spanish"),
        LanguageOption(code: "fr", displayName: "Français", englishName: "French"),
        LanguageOption(code: "de", displayName: "Deutsch", englishName: "German"),
        LanguageOption(code: "ru", displayName: "Русский", englishName: "Russian")
    ]

    static func englishName(for code: String) -> String {
        all.first { $0.code == code }?.englishName ?? "Simplified Chinese"
    }
}

// MARK: - 错误与结果

enum AppTranslationError: LocalizedError {
    case emptyInput
    case notConfigured
    case invalidURL
    case unauthorized
    case http(Int)
    case badResponse
    case network(String)
    case timeout
    case system(String)

    var errorDescription: String? {
        switch self {
        case .emptyInput: return "没有可翻译的内容"
        case .notConfigured: return "API 配置不完整（需要 Base URL、模型名和 Key）"
        case .invalidURL: return "Base URL 格式不正确"
        case .unauthorized: return "API Key 无效或无权限"
        case .http(let code): return "API 返回错误（HTTP \(code)）"
        case .badResponse: return "API 返回内容无法解析"
        case .network(let message): return "网络不可用：\(message)"
        case .timeout: return "请求超时"
        case .system(let message): return "系统翻译失败：\(message)"
        }
    }
}

enum TranslationSource {
    case api
    case system

    var label: String {
        switch self {
        case .api: return "API 翻译"
        case .system: return "系统翻译"
        }
    }
}

struct TranslationOutcome {
    let text: String
    let source: TranslationSource
    /// 如果先尝试了 API 但失败，这里记录失败原因（结果来自系统翻译）
    let fallbackReason: String?
}

private struct ChatResponse: Decodable {
    struct Choice: Decodable {
        struct Message: Decodable {
            let content: String?
        }
        let message: Message
    }
    let choices: [Choice]
}

// MARK: - 翻译服务

/// 翻译策略：配置了可用的 API 就用 API；未配置，或调用失败时，自动回退到系统 Translation 框架。
@MainActor
@Observable
final class TranslationService {
    static let shared = TranslationService()

    let bridge = SystemTranslationBridge()

    var loadingIDs: Set<UUID> = []
    var failures: [UUID: String] = [:]
    var notices: [UUID: String] = [:]

    @ObservationIgnored private var cache: [String: TranslationOutcome] = [:]

    private init() {}

    // MARK: 设置读取

    private var defaults: UserDefaults { UserDefaults.standard }

    var targetLanguage: String {
        let value = defaults.string(forKey: SettingsKey.targetLanguage) ?? ""
        return value.isEmpty ? "zh-Hans" : value
    }

    private func apiSettings() -> (url: URL, model: String, key: String)? {
        let base = (defaults.string(forKey: SettingsKey.baseURL) ?? "").trimmed
        let model = (defaults.string(forKey: SettingsKey.model) ?? "").trimmed
        guard !base.isEmpty, !model.isEmpty else { return nil }
        guard let key = KeychainStore.load(), !key.trimmed.isEmpty else { return nil }
        var trimmedBase = base
        while trimmedBase.hasSuffix("/") { trimmedBase.removeLast() }
        guard let url = URL(string: trimmedBase + "/chat/completions") else { return nil }
        return (url, model, key.trimmed)
    }

    /// 已启用且配置完整
    var apiConfigured: Bool {
        guard defaults.bool(forKey: SettingsKey.aiEnabled) else { return false }
        return apiSettings() != nil
    }

    // MARK: 对外接口

    func translate(_ text: String, bypassCache: Bool = false) async throws -> TranslationOutcome {
        let trimmed = text.trimmed
        guard !trimmed.isEmpty else { throw AppTranslationError.emptyInput }

        let target = targetLanguage
        let cacheKey = target + "|" + trimmed.lowercased()
        if !bypassCache, let hit = cache[cacheKey] { return hit }

        var fallbackReason: String?
        if apiConfigured {
            do {
                let result = try await translateWithAPI(trimmed, target: target)
                let outcome = TranslationOutcome(text: result, source: .api, fallbackReason: nil)
                cache[cacheKey] = outcome
                return outcome
            } catch {
                fallbackReason = error.localizedDescription
            }
        }

        let result = try await bridge.translate(trimmed, target: target)
        let outcome = TranslationOutcome(text: result, source: .system, fallbackReason: fallbackReason)
        cache[cacheKey] = outcome
        return outcome
    }

    /// 给单词补上机器翻译（用户自己的释义不会被覆盖）
    func fill(_ word: WordEntry, force: Bool = false) async {
        guard word.modelContext != nil else { return }
        if !force && !word.displayMeaning.isEmpty { return }

        let id = word.id
        let spelling = word.spelling
        guard !loadingIDs.contains(id) else { return }

        loadingIDs.insert(id)
        failures[id] = nil
        notices[id] = nil
        defer { loadingIDs.remove(id) }

        do {
            let outcome = try await translate(spelling, bypassCache: force)
            guard word.modelContext != nil else { return }
            word.autoTranslation = outcome.text
            if let reason = outcome.fallbackReason {
                notices[id] = "API 不可用（\(reason)），已回退到系统翻译"
            }
        } catch {
            failures[id] = error.localizedDescription
        }
    }

    /// 设置页的“测试连接”：不管开关是否打开，直接测 API
    func testAPI() async -> Result<String, AppTranslationError> {
        do {
            let text = try await translateWithAPI("inspect", target: targetLanguage)
            return .success(text)
        } catch let error as AppTranslationError {
            return .failure(error)
        } catch {
            return .failure(.network(error.localizedDescription))
        }
    }

    // MARK: OpenAI 兼容接口

    private func translateWithAPI(_ text: String, target: String) async throws -> String {
        guard let settings = apiSettings() else {
            let base = (defaults.string(forKey: SettingsKey.baseURL) ?? "").trimmed
            if !base.isEmpty, URL(string: base) == nil { throw AppTranslationError.invalidURL }
            throw AppTranslationError.notConfigured
        }

        let language = LanguageOption.englishName(for: target)
        let system = """
        You are a translation engine for an English vocabulary-learning app. \
        Translate the user's English text into \(language). \
        If the input is a single word or a short phrase, reply with concise dictionary-style meanings, \
        including part-of-speech abbreviations when useful (for example: "n. 检查；v. 检查"). \
        Otherwise translate the whole text naturally. \
        Output only the translation, with no explanations and no quotation marks.
        """

        let body: [String: Any] = [
            "model": settings.model,
            "temperature": 0,
            "messages": [
                ["role": "system", "content": system],
                ["role": "user", "content": text]
            ]
        ]

        var request = URLRequest(url: settings.url, timeoutInterval: 20)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("Bearer \(settings.key)", forHTTPHeaderField: "Authorization")
        do {
            request.httpBody = try JSONSerialization.data(withJSONObject: body)
        } catch {
            throw AppTranslationError.badResponse
        }

        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await URLSession.shared.data(for: request)
        } catch let error as URLError {
            if error.code == .timedOut { throw AppTranslationError.timeout }
            throw AppTranslationError.network(error.localizedDescription)
        } catch {
            throw AppTranslationError.network(error.localizedDescription)
        }

        guard let http = response as? HTTPURLResponse else { throw AppTranslationError.badResponse }
        if http.statusCode == 401 || http.statusCode == 403 { throw AppTranslationError.unauthorized }
        guard (200..<300).contains(http.statusCode) else { throw AppTranslationError.http(http.statusCode) }

        guard
            let decoded = try? JSONDecoder().decode(ChatResponse.self, from: data),
            let content = decoded.choices.first?.message.content?.trimmed,
            !content.isEmpty
        else {
            throw AppTranslationError.badResponse
        }
        return content
    }
}
