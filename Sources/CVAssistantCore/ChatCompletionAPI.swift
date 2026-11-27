import Foundation

/// 构建 OpenAI 兼容 `/chat/completions` 请求，并解析响应。纯函数，便于测试。
public enum ChatCompletionAPI {
    public static let requestTimeout: TimeInterval = 30
    /// 单次翻译的原文上限，避免误选整篇文档产生高额费用。
    public static let maxSourceCharacters = 8_000

    public static func translationRequest(
        config: TranslationProviderConfig,
        apiKey: String?,
        text: String,
        source: TranslationLanguage,
        target: TranslationLanguage,
        stream: Bool
    ) throws -> URLRequest {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { throw TranslationError.emptyText }
        let limited = String(trimmed.prefix(maxSourceCharacters))
        let messages = [
            ["role": "system", "content": systemPrompt(source: source, target: target)],
            ["role": "user", "content": limited]
        ]
        return try makeRequest(config: config, apiKey: apiKey, messages: messages, stream: stream, maxTokens: nil)
    }

    /// 测试连接：发一条极短的非流式请求，验证地址、Key 和模型都可用。
    public static func connectionTestRequest(config: TranslationProviderConfig, apiKey: String?) throws -> URLRequest {
        let messages = [["role": "user", "content": "Reply with OK."]]
        return try makeRequest(config: config, apiKey: apiKey, messages: messages, stream: false, maxTokens: 8)
    }

    public static func systemPrompt(source: TranslationLanguage, target: TranslationLanguage) -> String {
        let from = source == .auto ? "the source language" : source.promptName
        return """
        You are a professional translation engine. Translate the user's text from \(from) into \(target.promptName). \
        Output only the translation. Keep the original formatting, line breaks, code, URLs and proper nouns. \
        Do not add explanations, notes or quotes.
        """
    }

    private static func makeRequest(
        config: TranslationProviderConfig,
        apiKey: String?,
        messages: [[String: String]],
        stream: Bool,
        maxTokens: Int?
    ) throws -> URLRequest {
        let url = try config.endpointURL()
        let model = config.trimmedModel
        guard !model.isEmpty else { throw TranslationError.missingModel }
        let key = apiKey?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if config.preset.requiresAPIKey, key.isEmpty {
            throw TranslationError.missingAPIKey
        }

        var body: [String: Any] = [
            "model": model,
            "messages": messages,
            "stream": stream,
            "temperature": 0.2
        ]
        if let maxTokens {
            body["max_tokens"] = maxTokens
        }

        var request = URLRequest(url: url, timeoutInterval: requestTimeout)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue(stream ? "text/event-stream" : "application/json", forHTTPHeaderField: "Accept")
        if !key.isEmpty {
            request.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization")
        }
        request.httpBody = try JSONSerialization.data(withJSONObject: body)
        return request
    }

    public enum StreamEvent: Equatable, Sendable {
        case delta(String)
        case done
        case ignored
    }

    /// 解析一行 SSE。只处理 `data:` 行，其余（注释、空行、event:）忽略。
    public static func parseStreamLine(_ line: String) throws -> StreamEvent {
        let trimmed = line.trimmingCharacters(in: .whitespaces)
        guard trimmed.hasPrefix("data:") else { return .ignored }
        let payload = trimmed.dropFirst("data:".count).trimmingCharacters(in: .whitespaces)
        if payload == "[DONE]" { return .done }
        guard !payload.isEmpty else { return .ignored }
        guard let data = payload.data(using: .utf8),
              let chunk = try? JSONDecoder().decode(StreamChunk.self, from: data)
        else {
            throw TranslationError.invalidResponse
        }
        if let message = chunk.error?.message {
            throw TranslationError.http(status: 200, message: message)
        }
        let content = chunk.choices?.first?.delta?.content ?? ""
        return content.isEmpty ? .ignored : .delta(content)
    }

    /// 解析非流式响应的正文内容。
    public static func parseCompletionContent(_ data: Data) throws -> String {
        guard let response = try? JSONDecoder().decode(CompletionResponse.self, from: data) else {
            throw TranslationError.invalidResponse
        }
        guard let content = response.choices?.first?.message?.content else {
            throw TranslationError.emptyResult
        }
        return content
    }

    /// 从错误响应体中提取服务商给出的错误说明，最多 200 字。
    public static func errorMessage(from data: Data) -> String? {
        if let envelope = try? JSONDecoder().decode(ErrorEnvelope.self, from: data),
           let message = envelope.error?.message ?? envelope.message,
           !message.isEmpty {
            return String(message.prefix(200))
        }
        let text = String(decoding: data.prefix(200), as: UTF8.self)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return text.isEmpty ? nil : text
    }

    private struct StreamChunk: Decodable {
        struct Choice: Decodable {
            struct Delta: Decodable { let content: String? }
            let delta: Delta?
        }
        let choices: [Choice]?
        let error: APIError?
    }

    private struct CompletionResponse: Decodable {
        struct Choice: Decodable {
            struct Message: Decodable { let content: String? }
            let message: Message?
        }
        let choices: [Choice]?
    }

    private struct APIError: Decodable {
        let message: String?
    }

    private struct ErrorEnvelope: Decodable {
        let error: APIError?
        let message: String?
    }
}
