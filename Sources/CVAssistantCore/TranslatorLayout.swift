import Foundation

/// 翻译窗口的显示规则与偏好。
public enum TranslatorPlacement: Equatable, Sendable {
    /// 短文本：窗口出现在鼠标附近。
    case nearMouse
    /// 长文本：窗口出现在屏幕水平居中、偏上的位置。
    case upperCenter
    /// 只呼出窗口查看结果：屏幕正中央。
    case screenCenter

    /// 不超过这个字数且没有换行，算作短文本。
    public static let shortTextMaxCharacters = 80

    public static func placement(for text: String) -> TranslatorPlacement {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let isShort = trimmed.count <= shortTextMaxCharacters
            && !trimmed.contains(where: \.isNewline)
        return isShort ? .nearMouse : .upperCenter
    }
}

public extension TranslationSettings {
    static let translatorWidthRange: ClosedRange<Double> = 320...1_000
    static let defaultTranslatorWidth: Double = 420
}

public enum TranslatorLayoutKeys {
    static let showsFullLayout = "translation.translator.showsFullLayout"
    static let width = "translation.translator.width"
}
