import Foundation
import Testing
@testable import CVAssistantCore

private func makeDefaults() -> (UserDefaults, String) {
    let suiteName = "CVAssistantTranslationTests-\(UUID().uuidString)"
    return (UserDefaults(suiteName: suiteName)!, suiteName)
}

private let deepSeekConfig = TranslationProviderConfig.defaults(for: .deepSeek)

// MARK: - Language

@Test func detectorRecognizesEnglishAndChinese() {
    #expect(TranslationLanguageDetector.detect("It is written for large enterprises, and especially regulated ones.") == .english)
    #expect(TranslationLanguageDetector.detect("本文件面向大型企业，尤其是受监管的企业。") == .simplifiedChinese)
    #expect(TranslationLanguageDetector.detect("   ") == nil)
}

@Test func autoTargetPicksPreferredOrFallback() {
    #expect(TranslationLanguageDetector.resolveTarget(requested: .auto, detectedSource: .english, preferred: .simplifiedChinese) == .simplifiedChinese)
    #expect(TranslationLanguageDetector.resolveTarget(requested: .auto, detectedSource: .simplifiedChinese, preferred: .simplifiedChinese) == .english)
    #expect(TranslationLanguageDetector.resolveTarget(requested: .auto, detectedSource: .traditionalChinese, preferred: .simplifiedChinese) == .english)
    #expect(TranslationLanguageDetector.resolveTarget(requested: .auto, detectedSource: .english, preferred: .english) == .simplifiedChinese)
    #expect(TranslationLanguageDetector.resolveTarget(requested: .auto, detectedSource: nil, preferred: .japanese) == .japanese)
    #expect(TranslationLanguageDetector.resolveTarget(requested: .french, detectedSource: .english, preferred: .simplifiedChinese) == .french)
}

// MARK: - Endpoint

@Test func endpointNormalizesBaseURLVariants() throws {
    func endpoint(_ base: String) throws -> String {
        try TranslationProviderConfig(presetID: "custom", baseURL: base, model: "m").endpointURL().absoluteString
    }
    #expect(try endpoint("https://api.deepseek.com") == "https://api.deepseek.com/chat/completions")
    #expect(try endpoint("https://api.openai.com/v1/") == "https://api.openai.com/v1/chat/completions")
    #expect(try endpoint(" https://x.com/v1/chat/completions ") == "https://x.com/v1/chat/completions")
    #expect(try endpoint("http://localhost:11434/v1") == "http://localhost:11434/v1/chat/completions")
}

@Test func endpointRejectsInvalidOrInsecureURLs() {
    func error(_ base: String) -> TranslationError? {
        do {
            _ = try TranslationProviderConfig(presetID: "custom", baseURL: base, model: "m").endpointURL()
            return nil
        } catch {
            return error as? TranslationError
        }
    }
    #expect(error("") == .invalidBaseURL)
    #expect(error("api.deepseek.com") == .invalidBaseURL)
    #expect(error("ftp://example.com") == .invalidBaseURL)
    #expect(error("http://example.com/v1") == .insecureBaseURL)
}

// MARK: - Request

@Test func translationRequestHasAuthModelAndPrompt() throws {
    let request = try ChatCompletionAPI.translationRequest(
        config: deepSeekConfig, apiKey: " sk-test ", text: "  Hello  ",
        source: .auto, target: .simplifiedChinese, stream: true
    )
    #expect(request.httpMethod == "POST")
    #expect(request.url?.absoluteString == "https://api.deepseek.com/chat/completions")
    #expect(request.value(forHTTPHeaderField: "Authorization") == "Bearer sk-test")
    #expect(request.value(forHTTPHeaderField: "Accept") == "text/event-stream")

    let body = try #require(request.httpBody)
    let json = try #require(try JSONSerialization.jsonObject(with: body) as? [String: Any])
    #expect(json["model"] as? String == "deepseek-chat")
    #expect(json["stream"] as? Bool == true)
    let messages = try #require(json["messages"] as? [[String: String]])
    #expect(messages.count == 2)
    #expect(messages[0]["content"]?.contains("Simplified Chinese") == true)
    #expect(messages[1]["content"] == "Hello")
}

@Test func translationRequestValidatesInputs() {
    #expect(throws: TranslationError.emptyText) {
        try ChatCompletionAPI.translationRequest(config: deepSeekConfig, apiKey: "k", text: " \n", source: .auto, target: .english, stream: false)
    }
    #expect(throws: TranslationError.missingAPIKey) {
        try ChatCompletionAPI.translationRequest(config: deepSeekConfig, apiKey: "  ", text: "hi", source: .auto, target: .english, stream: false)
    }
    let noModel = TranslationProviderConfig(presetID: "deepseek", baseURL: "https://api.deepseek.com", model: " ")
    #expect(throws: TranslationError.missingModel) {
        try ChatCompletionAPI.connectionTestRequest(config: noModel, apiKey: "k")
    }
}

@Test func localProviderWorksWithoutAPIKey() throws {
    let request = try ChatCompletionAPI.connectionTestRequest(config: .defaults(for: .ollama), apiKey: nil)
    #expect(request.value(forHTTPHeaderField: "Authorization") == nil)
    let json = try #require(try JSONSerialization.jsonObject(with: request.httpBody!) as? [String: Any])
    #expect(json["max_tokens"] as? Int == 8)
    #expect(json["stream"] as? Bool == false)
}

@Test func translationRequestTruncatesOverlongText() throws {
    let text = String(repeating: "a", count: ChatCompletionAPI.maxSourceCharacters + 100)
    let request = try ChatCompletionAPI.translationRequest(config: deepSeekConfig, apiKey: "k", text: text, source: .english, target: .simplifiedChinese, stream: false)
    let json = try #require(try JSONSerialization.jsonObject(with: request.httpBody!) as? [String: Any])
    let messages = try #require(json["messages"] as? [[String: String]])
    #expect(messages[1]["content"]?.count == ChatCompletionAPI.maxSourceCharacters)
}

// MARK: - Response parsing

@Test func streamLineParsing() throws {
    #expect(try ChatCompletionAPI.parseStreamLine(#"data: {"choices":[{"delta":{"content":"你好"}}]}"#) == .delta("你好"))
    #expect(try ChatCompletionAPI.parseStreamLine(#"data: {"choices":[{"delta":{"role":"assistant"}}]}"#) == .ignored)
    #expect(try ChatCompletionAPI.parseStreamLine("data: [DONE]") == .done)
    #expect(try ChatCompletionAPI.parseStreamLine(": keep-alive") == .ignored)
    #expect(try ChatCompletionAPI.parseStreamLine("") == .ignored)
    #expect(throws: TranslationError.invalidResponse) { try ChatCompletionAPI.parseStreamLine("data: not-json") }
    #expect(throws: TranslationError.http(status: 200, message: "quota")) {
        try ChatCompletionAPI.parseStreamLine(#"data: {"error":{"message":"quota"}}"#)
    }
}

@Test func completionAndErrorParsing() throws {
    let ok = Data(#"{"choices":[{"message":{"role":"assistant","content":"OK"}}]}"#.utf8)
    #expect(try ChatCompletionAPI.parseCompletionContent(ok) == "OK")
    #expect(throws: TranslationError.emptyResult) { try ChatCompletionAPI.parseCompletionContent(Data(#"{"choices":[]}"#.utf8)) }
    #expect(throws: TranslationError.invalidResponse) { try ChatCompletionAPI.parseCompletionContent(Data("<html>".utf8)) }

    #expect(ChatCompletionAPI.errorMessage(from: Data(#"{"error":{"message":"Invalid key"}}"#.utf8)) == "Invalid key")
    #expect(ChatCompletionAPI.errorMessage(from: Data(#"{"message":"Not found"}"#.utf8)) == "Not found")
    #expect(ChatCompletionAPI.errorMessage(from: Data("Bad Gateway".utf8)) == "Bad Gateway")
    #expect(ChatCompletionAPI.errorMessage(from: Data()) == nil)
}

@Test func httpErrorDescriptionsGiveHints() {
    #expect(TranslationError.http(status: 401, message: nil).errorDescription?.contains("API Key") == true)
    #expect(TranslationError.http(status: 404, message: "x").errorDescription?.contains("模型名称") == true)
}

// MARK: - Settings

@Test func translationSettingsPersistPerProviderConfig() {
    let (defaults, suiteName) = makeDefaults()
    defer { defaults.removePersistentDomain(forName: suiteName) }
    let settings = TranslationSettings(defaults: defaults)

    #expect(settings.activePresetID == "deepseek")
    #expect(settings.activeConfig == .defaults(for: .deepSeek))
    #expect(settings.preferredTargetLanguage == .simplifiedChinese)

    let custom = TranslationProviderConfig(presetID: "custom", baseURL: "https://my.ai/v1", model: "m1", displayName: "公司模型")
    settings.save(custom)
    settings.activePresetID = "custom"
    settings.preferredTargetLanguage = .japanese

    let reloaded = TranslationSettings(defaults: defaults)
    #expect(reloaded.activeConfig == custom)
    #expect(reloaded.activeConfig.resolvedDisplayName == "公司模型")
    #expect(reloaded.config(forPresetID: "deepseek") == .defaults(for: .deepSeek))
    #expect(reloaded.preferredTargetLanguage == .japanese)

    reloaded.activePresetID = "unknown"
    #expect(reloaded.activePresetID == "deepseek")
}

@Test func translationHotKeysHaveDefaultsAndPersist() {
    let (defaults, suiteName) = makeDefaults()
    defer { defaults.removePersistentDomain(forName: suiteName) }
    let settings = AppSettings(defaults: defaults)

    #expect(settings.translateSelectionHotKey == HotKeyCombo(keyCode: 2, modifiers: 2_304))
    #expect(settings.showTranslatorHotKey == HotKeyCombo(keyCode: 3, modifiers: 2_304))
    #expect(settings.historyHotKey == HotKeyCombo(keyCode: 8, modifiers: 768))

    settings.translateSelectionHotKey = HotKeyCombo(keyCode: 17, modifiers: 256)
    #expect(AppSettings(defaults: defaults).translateSelectionHotKey == HotKeyCombo(keyCode: 17, modifiers: 256))
}

// MARK: - Translator layout

@Test func placementFollowsTextLength() {
    #expect(TranslatorPlacement.placement(for: "enterprise") == .nearMouse)
    #expect(TranslatorPlacement.placement(for: "  It is written for large enterprises.  ") == .nearMouse)
    #expect(TranslatorPlacement.placement(for: "line one\nline two") == .upperCenter)
    #expect(TranslatorPlacement.placement(for: String(repeating: "a", count: 81)) == .upperCenter)
    #expect(TranslatorPlacement.placement(for: String(repeating: "a", count: 80)) == .nearMouse)
}

@Test func translatorLayoutPreferencesPersistAndClamp() {
    let (defaults, suiteName) = makeDefaults()
    defer { defaults.removePersistentDomain(forName: suiteName) }
    let settings = TranslationSettings(defaults: defaults)

    #expect(settings.showsFullTranslatorLayout == false)
    #expect(settings.translatorWidth == TranslationSettings.defaultTranslatorWidth)

    settings.showsFullTranslatorLayout = true
    settings.translatorWidth = 600
    let reloaded = TranslationSettings(defaults: defaults)
    #expect(reloaded.showsFullTranslatorLayout)
    #expect(reloaded.translatorWidth == 600)

    reloaded.translatorWidth = 50
    #expect(reloaded.translatorWidth == TranslationSettings.translatorWidthRange.lowerBound)
    reloaded.translatorWidth = 5_000
    #expect(reloaded.translatorWidth == TranslationSettings.translatorWidthRange.upperBound)
}

@Test func historyResetPreferencesHaveDefaultsAndPersist() {
    let (defaults, suiteName) = makeDefaults()
    defer { defaults.removePersistentDomain(forName: suiteName) }
    let settings = AppSettings(defaults: defaults)

    #expect(settings.clearsSearchOnHide)
    #expect(!settings.resetsFilterModeOnHide)
    #expect(!settings.resetsFavoriteGroupOnHide)

    settings.clearsSearchOnHide = false
    settings.resetsFilterModeOnHide = true
    settings.resetsFavoriteGroupOnHide = true
    let reloaded = AppSettings(defaults: defaults)
    #expect(!reloaded.clearsSearchOnHide)
    #expect(reloaded.resetsFilterModeOnHide)
    #expect(reloaded.resetsFavoriteGroupOnHide)
}
