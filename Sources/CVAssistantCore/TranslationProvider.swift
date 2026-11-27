import Foundation

/// 内置服务商预设。所有预设都走 OpenAI 兼容的 `/chat/completions` 接口。
public struct TranslationProviderPreset: Equatable, Sendable {
    public let id: String
    public let name: String
    public let defaultBaseURL: String
    public let defaultModel: String
    public let requiresAPIKey: Bool

    public static let deepSeek = TranslationProviderPreset(
        id: "deepseek", name: "DeepSeek",
        defaultBaseURL: "https://api.deepseek.com", defaultModel: "deepseek-chat", requiresAPIKey: true
    )
    public static let openAI = TranslationProviderPreset(
        id: "openai", name: "OpenAI",
        defaultBaseURL: "https://api.openai.com/v1", defaultModel: "gpt-4o-mini", requiresAPIKey: true
    )
    public static let moonshot = TranslationProviderPreset(
        id: "moonshot", name: "Kimi",
        defaultBaseURL: "https://api.moonshot.cn/v1", defaultModel: "moonshot-v1-8k", requiresAPIKey: true
    )
    public static let qwen = TranslationProviderPreset(
        id: "qwen", name: "通义千问",
        defaultBaseURL: "https://dashscope.aliyuncs.com/compatible-mode/v1", defaultModel: "qwen-turbo", requiresAPIKey: true
    )
    public static let zhipu = TranslationProviderPreset(
        id: "zhipu", name: "智谱 GLM",
        defaultBaseURL: "https://open.bigmodel.cn/api/paas/v4", defaultModel: "glm-4-flash", requiresAPIKey: true
    )
    public static let ollama = TranslationProviderPreset(
        id: "ollama", name: "Ollama 本地",
        defaultBaseURL: "http://localhost:11434/v1", defaultModel: "qwen2.5", requiresAPIKey: false
    )
    public static let custom = TranslationProviderPreset(
        id: "custom", name: "自定义（OpenAI 兼容）",
        defaultBaseURL: "", defaultModel: "", requiresAPIKey: false
    )

    public static let all: [TranslationProviderPreset] = [deepSeek, openAI, moonshot, qwen, zhipu, ollama, custom]

    public static func preset(id: String) -> TranslationProviderPreset {
        all.first { $0.id == id } ?? deepSeek
    }
}

/// 某个服务商的可编辑配置。API Key 不在这里，单独存钥匙串。
public struct TranslationProviderConfig: Codable, Equatable, Sendable {
    public var presetID: String
    public var baseURL: String
    public var model: String
    /// 自定义服务商的显示名称，留空时使用预设名称。
    public var displayName: String

    public init(presetID: String, baseURL: String, model: String, displayName: String = "") {
        self.presetID = presetID
        self.baseURL = baseURL
        self.model = model
        self.displayName = displayName
    }

    public static func defaults(for preset: TranslationProviderPreset) -> TranslationProviderConfig {
        TranslationProviderConfig(presetID: preset.id, baseURL: preset.defaultBaseURL, model: preset.defaultModel)
    }

    public var preset: TranslationProviderPreset {
        .preset(id: presetID)
    }

    public var resolvedDisplayName: String {
        let trimmed = displayName.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? preset.name : trimmed
    }

    /// 把用户填写的地址规范化为完整的 `/chat/completions` 端点。
    /// 允许填写 `https://host`、`https://host/v1` 或完整端点；只有本机地址允许 http。
    public func endpointURL() throws -> URL {
        var text = baseURL.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { throw TranslationError.invalidBaseURL }
        while text.hasSuffix("/") { text.removeLast() }
        if !text.hasSuffix("/chat/completions") {
            text += "/chat/completions"
        }
        guard let url = URL(string: text),
              let scheme = url.scheme?.lowercased(),
              let host = url.host?.lowercased(),
              !host.isEmpty
        else {
            throw TranslationError.invalidBaseURL
        }
        switch scheme {
        case "https":
            return url
        case "http" where Self.localHosts.contains(host):
            return url
        case "http":
            throw TranslationError.insecureBaseURL
        default:
            throw TranslationError.invalidBaseURL
        }
    }

    public var trimmedModel: String {
        model.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static let localHosts: Set<String> = ["localhost", "127.0.0.1", "::1", "[::1]"]
}

public enum TranslationError: LocalizedError, Equatable, Sendable {
    case emptyText
    case invalidBaseURL
    case insecureBaseURL
    case missingModel
    case missingAPIKey
    case http(status: Int, message: String?)
    case invalidResponse
    case emptyResult
    case network(String)

    public var errorDescription: String? {
        switch self {
        case .emptyText:
            return "没有需要翻译的文字。"
        case .invalidBaseURL:
            return "接口地址无效，请填写类似 https://api.deepseek.com 的地址。"
        case .insecureBaseURL:
            return "为保护 API Key，非本机地址必须使用 https。"
        case .missingModel:
            return "请填写模型名称。"
        case .missingAPIKey:
            return "请先在设置中填写 API Key。"
        case .http(let status, let message):
            let hint: String
            switch status {
            case 401, 403: hint = "API Key 无效或没有权限"
            case 404: hint = "接口地址或模型名称不正确"
            case 402: hint = "账户余额不足"
            case 429: hint = "请求过于频繁或额度已用完"
            case 500...599: hint = "服务商暂时不可用"
            default: hint = "请求失败"
            }
            if let message, !message.isEmpty {
                return "\(hint)（HTTP \(status)）：\(message)"
            }
            return "\(hint)（HTTP \(status)）。"
        case .invalidResponse:
            return "服务商返回的数据无法识别，请确认它兼容 OpenAI 接口。"
        case .emptyResult:
            return "服务商没有返回翻译结果。"
        case .network(let message):
            return "网络请求失败：\(message)"
        }
    }
}
