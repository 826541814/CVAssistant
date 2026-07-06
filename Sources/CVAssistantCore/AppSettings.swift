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

    public var iCloudSyncEnabled: Bool {
        get { defaults.bool(forKey: Keys.iCloudSyncEnabled) }
        set { defaults.set(newValue, forKey: Keys.iCloudSyncEnabled) }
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
            Keys.iCloudSyncEnabled: false,
            Keys.showDockIcon: false,
            Keys.hotKeyCode: Self.defaultHotKeyCode,
            Keys.hotKeyModifiers: Self.defaultHotKeyModifiers,
            Keys.excludedBundleIDs: []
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

    private enum Keys {
        static let maxHistoryItems = "maxHistoryItems"
        static let isRecordingPaused = "isRecordingPaused"
        static let iCloudSyncEnabled = "iCloudSyncEnabled"
        static let showDockIcon = "showDockIcon"
        static let hotKeyCode = "hotKeyCode"
        static let hotKeyModifiers = "hotKeyModifiers"
        static let excludedBundleIDs = "excludedBundleIDs"
        static let didMigrateDefaultHotKeyToCommandShiftC = "didMigrateDefaultHotKeyToCommandShiftC"
    }
}

public extension Notification.Name {
    static let cvAssistantHotKeyChanged = Notification.Name("cvAssistantHotKeyChanged")
    static let cvAssistantSuppressClipboardHash = Notification.Name("cvAssistantSuppressClipboardHash")
}
