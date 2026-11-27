import Foundation

public final class AppSettings: @unchecked Sendable {
    private let defaults: UserDefaults

    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        registerDefaults()
        migrateDefaultHotKeyIfNeeded()
    }

    public var maxHistoryItems: Int {
        get { defaults.integer(forKey: Keys.maxHistoryItems) }
        set { defaults.set(Self.clampedHistoryLimit(newValue), forKey: Keys.maxHistoryItems) }
    }

    public var isRecordingPaused: Bool {
        get { defaults.bool(forKey: Keys.isRecordingPaused) }
        set { defaults.set(newValue, forKey: Keys.isRecordingPaused) }
    }

    /// 历史窗口隐藏后清空搜索框。默认开启。
    public var clearsSearchOnHide: Bool {
        get { defaults.bool(forKey: Keys.clearsSearchOnHide) }
        set { defaults.set(newValue, forKey: Keys.clearsSearchOnHide) }
    }

    /// 历史窗口隐藏后回到“全部”标签。默认关闭（保留上次的全部/收藏）。
    public var resetsFilterModeOnHide: Bool {
        get { defaults.bool(forKey: Keys.resetsFilterModeOnHide) }
        set { defaults.set(newValue, forKey: Keys.resetsFilterModeOnHide) }
    }

    /// 历史窗口隐藏后收藏分组回到“全部”。默认关闭（保留上次选的分组）。
    public var resetsFavoriteGroupOnHide: Bool {
        get { defaults.bool(forKey: Keys.resetsFavoriteGroupOnHide) }
        set { defaults.set(newValue, forKey: Keys.resetsFavoriteGroupOnHide) }
    }

    public var showDockIcon: Bool {
        get { defaults.bool(forKey: Keys.showDockIcon) }
        set { defaults.set(newValue, forKey: Keys.showDockIcon) }
    }

    public var hotKeyCode: Int {
        get { defaults.integer(forKey: Keys.hotKeyCode) }
        set { defaults.set(newValue, forKey: Keys.hotKeyCode) }
    }

    public var hotKeyModifiers: Int {
        get { defaults.integer(forKey: Keys.hotKeyModifiers) }
        set { defaults.set(newValue, forKey: Keys.hotKeyModifiers) }
    }

    /// 选中文字后直接翻译的快捷键，默认 Command + Option + D。
    public var translateSelectionHotKey: HotKeyCombo {
        get { hotKey(codeKey: Keys.translateSelectionHotKeyCode, modifiersKey: Keys.translateSelectionHotKeyModifiers) }
        set { setHotKey(newValue, codeKey: Keys.translateSelectionHotKeyCode, modifiersKey: Keys.translateSelectionHotKeyModifiers) }
    }

    /// 只呼出翻译窗口（查看上次结果）的快捷键，默认 Command + Option + F。
    public var showTranslatorHotKey: HotKeyCombo {
        get { hotKey(codeKey: Keys.showTranslatorHotKeyCode, modifiersKey: Keys.showTranslatorHotKeyModifiers) }
        set { setHotKey(newValue, codeKey: Keys.showTranslatorHotKeyCode, modifiersKey: Keys.showTranslatorHotKeyModifiers) }
    }

    public var historyHotKey: HotKeyCombo {
        HotKeyCombo(keyCode: hotKeyCode, modifiers: hotKeyModifiers)
    }

    private func hotKey(codeKey: String, modifiersKey: String) -> HotKeyCombo {
        HotKeyCombo(keyCode: defaults.integer(forKey: codeKey), modifiers: defaults.integer(forKey: modifiersKey))
    }

    private func setHotKey(_ combo: HotKeyCombo, codeKey: String, modifiersKey: String) {
        defaults.set(combo.keyCode, forKey: codeKey)
        defaults.set(combo.modifiers, forKey: modifiersKey)
    }

    public var excludedBundleIDs: [String] {
        get { defaults.stringArray(forKey: Keys.excludedBundleIDs) ?? [] }
        set { defaults.set(Array(Set(newValue)).sorted(), forKey: Keys.excludedBundleIDs) }
    }

    public func isExcluded(bundleID: String?) -> Bool {
        guard let bundleID else { return false }
        return excludedBundleIDs.contains(bundleID)
    }

    public func addExcludedBundleID(_ bundleID: String) {
        var ids = excludedBundleIDs
        guard !ids.contains(bundleID) else { return }
        ids.append(bundleID)
        excludedBundleIDs = ids
    }

    public func removeExcludedBundleID(_ bundleID: String) {
        excludedBundleIDs = excludedBundleIDs.filter { $0 != bundleID }
    }

    public static func clampedHistoryLimit(_ value: Int) -> Int {
        min(max(value, 20), 5_000)
    }

    private func registerDefaults() {
        defaults.register(defaults: [
            Keys.maxHistoryItems: 500,
            Keys.isRecordingPaused: false,
            Keys.showDockIcon: false,
            Keys.clearsSearchOnHide: true,
            Keys.resetsFilterModeOnHide: false,
            Keys.resetsFavoriteGroupOnHide: false,
            Keys.hotKeyCode: Self.defaultHotKeyCode,
            Keys.hotKeyModifiers: Self.defaultHotKeyModifiers,
            Keys.excludedBundleIDs: [],
            Keys.translateSelectionHotKeyCode: Self.defaultTranslateSelectionKeyCode,
            Keys.translateSelectionHotKeyModifiers: Self.commandOptionModifiers,
            Keys.showTranslatorHotKeyCode: Self.defaultShowTranslatorKeyCode,
            Keys.showTranslatorHotKeyModifiers: Self.commandOptionModifiers
        ])
    }

    private func migrateDefaultHotKeyIfNeeded() {
        guard !defaults.bool(forKey: Keys.didMigrateDefaultHotKeyToCommandShiftC) else {
            return
        }
        if hotKeyCode == Self.oldDefaultHotKeyCode,
           hotKeyModifiers == Self.oldDefaultHotKeyModifiers {
            hotKeyCode = Self.defaultHotKeyCode
            hotKeyModifiers = Self.defaultHotKeyModifiers
        }
        defaults.set(true, forKey: Keys.didMigrateDefaultHotKeyToCommandShiftC)
    }

    private static let defaultHotKeyCode = 8
    private static let defaultHotKeyModifiers = 768
    private static let oldDefaultHotKeyCode = 9
    private static let oldDefaultHotKeyModifiers = 2_304
    /// Carbon cmdKey(256) | optionKey(2048)。
    private static let commandOptionModifiers = 2_304
    /// kVK_ANSI_D
    private static let defaultTranslateSelectionKeyCode = 2
    /// kVK_ANSI_F
    private static let defaultShowTranslatorKeyCode = 3

    private enum Keys {
        static let maxHistoryItems = "maxHistoryItems"
        static let isRecordingPaused = "isRecordingPaused"
        static let showDockIcon = "showDockIcon"
        static let clearsSearchOnHide = "history.clearsSearchOnHide"
        static let resetsFilterModeOnHide = "history.resetsFilterModeOnHide"
        static let resetsFavoriteGroupOnHide = "history.resetsFavoriteGroupOnHide"
        static let hotKeyCode = "hotKeyCode"
        static let hotKeyModifiers = "hotKeyModifiers"
        static let excludedBundleIDs = "excludedBundleIDs"
        static let didMigrateDefaultHotKeyToCommandShiftC = "didMigrateDefaultHotKeyToCommandShiftC"
        static let translateSelectionHotKeyCode = "translateSelectionHotKeyCode"
        static let translateSelectionHotKeyModifiers = "translateSelectionHotKeyModifiers"
        static let showTranslatorHotKeyCode = "showTranslatorHotKeyCode"
        static let showTranslatorHotKeyModifiers = "showTranslatorHotKeyModifiers"
    }
}

/// 一组全局快捷键：Carbon 虚拟键码 + Carbon 修饰键位。
public struct HotKeyCombo: Equatable, Hashable, Sendable {
    public let keyCode: Int
    public let modifiers: Int

    public init(keyCode: Int, modifiers: Int) {
        self.keyCode = keyCode
        self.modifiers = modifiers
    }
}

public extension Notification.Name {
    static let cvAssistantHotKeyChanged = Notification.Name("cvAssistantHotKeyChanged")
    static let cvAssistantSuppressClipboardHash = Notification.Name("cvAssistantSuppressClipboardHash")
}
