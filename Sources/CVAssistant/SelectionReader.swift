import AppKit
import ApplicationServices

/// 读取当前前台 App 中选中的文字。
/// 先走辅助功能 API（不碰剪贴板）；读不到时模拟 Command+C，读完后恢复原剪贴板内容。
@MainActor
enum SelectionReader {
    private static let copyTimeout: TimeInterval = 0.4
    private static let pollInterval: TimeInterval = 0.02

    /// `suspendRecording`/`resumeRecording`：模拟复制期间暂停剪贴板历史记录，避免选中内容被记入历史。
    static func readSelectedText(
        suspendRecording: () -> Void,
        resumeRecording: @escaping () -> Void
    ) async -> String? {
        if let text = selectedTextViaAccessibility() {
            return text
        }
        suspendRecording()
        defer { resumeRecording() }
        return await selectedTextViaCopy()
    }

    private static func selectedTextViaAccessibility() -> String? {
        let systemWide = AXUIElementCreateSystemWide()
        var focused: CFTypeRef?
        guard AXUIElementCopyAttributeValue(systemWide, "AXFocusedUIElement" as CFString, &focused) == .success,
              let focused,
              CFGetTypeID(focused) == AXUIElementGetTypeID()
        else {
            return nil
        }
        var selected: CFTypeRef?
        // swiftlint:disable:next force_cast
        let element = focused as! AXUIElement
        guard AXUIElementCopyAttributeValue(element, "AXSelectedText" as CFString, &selected) == .success,
              let text = selected as? String
        else {
            return nil
        }
        return normalized(text)
    }

    private static func selectedTextViaCopy() async -> String? {
        let pasteboard = NSPasteboard.general
        let snapshot = PasteboardSnapshot(pasteboard: pasteboard)
        let originalChangeCount = pasteboard.changeCount

        PasteSimulator.copyFromFrontmostApp()

        let deadline = Date().addingTimeInterval(copyTimeout)
        while pasteboard.changeCount == originalChangeCount, Date() < deadline {
            try? await Task.sleep(nanoseconds: UInt64(pollInterval * 1_000_000_000))
        }
        guard pasteboard.changeCount != originalChangeCount else {
            return nil
        }
        let text = pasteboard.string(forType: .string)
        snapshot.restore(to: pasteboard)
        return text.flatMap(normalized)
    }

    private static func normalized(_ text: String) -> String? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }
}

/// 剪贴板全部条目、全部类型的数据快照。
private struct PasteboardSnapshot {
    private let items: [[(NSPasteboard.PasteboardType, Data)]]

    init(pasteboard: NSPasteboard) {
        items = (pasteboard.pasteboardItems ?? []).map { item in
            item.types.compactMap { type in
                item.data(forType: type).map { (type, $0) }
            }
        }
    }

    func restore(to pasteboard: NSPasteboard) {
        pasteboard.clearContents()
        guard !items.isEmpty else { return }
        let restored = items.map { entries -> NSPasteboardItem in
            let item = NSPasteboardItem()
            for (type, data) in entries {
                item.setData(data, forType: type)
            }
            return item
        }
        pasteboard.writeObjects(restored)
    }
}
