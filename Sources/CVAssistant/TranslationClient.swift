import CVAssistantCore
import Foundation

/// 调用 OpenAI 兼容接口完成翻译与连接测试。
struct TranslationClient: Sendable {
    private let session: URLSession

    init(session: URLSession = .shared) {
        self.session = session
    }

    /// 流式翻译：逐段返回增量文本。
    func translate(
        text: String,
        source: TranslationLanguage,
        target: TranslationLanguage,
        config: TranslationProviderConfig,
        apiKey: String?
    ) -> AsyncThrowingStream<String, Error> {
        AsyncThrowingStream { continuation in
            let task = Task {
                do {
                    let request = try ChatCompletionAPI.translationRequest(
                        config: config, apiKey: apiKey, text: text,
                        source: source, target: target, stream: true
                    )
                    let (bytes, response) = try await session.bytes(for: request)
                    try await Self.validate(response: response, bytes: bytes)

                    var receivedAny = false
                    for try await line in bytes.lines {
                        switch try ChatCompletionAPI.parseStreamLine(line) {
                        case .delta(let piece):
                            receivedAny = true
                            continuation.yield(piece)
                        case .done:
                            continuation.finish(throwing: receivedAny ? nil : TranslationError.emptyResult)
                            return
                        case .ignored:
                            continue
                        }
                    }
                    continuation.finish(throwing: receivedAny ? nil : TranslationError.emptyResult)
                } catch {
                    continuation.finish(throwing: Self.mapError(error))
                }
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }

    /// 测试连接：成功时返回响应耗时（秒）。
    func testConnection(config: TranslationProviderConfig, apiKey: String?) async throws -> TimeInterval {
        let start = Date()
        do {
            let request = try ChatCompletionAPI.connectionTestRequest(config: config, apiKey: apiKey)
            let (data, response) = try await session.data(for: request)
            guard let http = response as? HTTPURLResponse else { throw TranslationError.invalidResponse }
            guard (200..<300).contains(http.statusCode) else {
                throw TranslationError.http(status: http.statusCode, message: ChatCompletionAPI.errorMessage(from: data))
            }
            _ = try ChatCompletionAPI.parseCompletionContent(data)
            return Date().timeIntervalSince(start)
        } catch {
            throw Self.mapError(error)
        }
    }

    private static func validate(response: URLResponse, bytes: URLSession.AsyncBytes) async throws {
        guard let http = response as? HTTPURLResponse else { throw TranslationError.invalidResponse }
        guard (200..<300).contains(http.statusCode) else {
            var body = Data()
            for try await byte in bytes {
                body.append(byte)
                if body.count >= 4_096 { break }
            }
            throw TranslationError.http(status: http.statusCode, message: ChatCompletionAPI.errorMessage(from: body))
        }
    }

    private static func mapError(_ error: Error) -> Error {
        if error is TranslationError || error is CancellationError { return error }
        if let urlError = error as? URLError {
            if urlError.code == .cancelled { return CancellationError() }
            if urlError.code == .timedOut { return TranslationError.network("请求超时") }
            return TranslationError.network(urlError.localizedDescription)
        }
        return TranslationError.network(error.localizedDescription)
    }
}
