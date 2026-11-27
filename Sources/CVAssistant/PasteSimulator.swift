import AppKit
import ApplicationServices
import Carbon

/// 向当前前台 App 模拟 Command+按键。需要“辅助功能”权限。
@MainActor
enum PasteSimulator {
    /// 面板隐藏后，等待目标 App 窗口重新成为 key window 再发送按键。
    private static let pasteDelay: TimeInterval = 0.05

    /// 等价于 `kAXTrustedCheckOptionPrompt`；直接引用该全局变量在 Swift 6 严格并发下无法编译。
    private static let trustedCheckPromptKey = "AXTrustedCheckOptionPrompt"

    /// 是否已获得辅助功能权限；`prompt` 为 true 时，未授权会弹出系统授权提示。
    static func isTrusted(prompt: Bool) -> Bool {
        let options = [trustedCheckPromptKey: prompt] as CFDictionary
        return AXIsProcessTrustedWithOptions(options)
    }

    /// 延迟发送 Command+V 到当前拥有键盘焦点的 App。
    static func pasteToFrontmostApp() {
        DispatchQueue.main.asyncAfter(deadline: .now() + pasteDelay) {
            postCommand(keyCode: CGKeyCode(kVK_ANSI_V))
        }
    }

    /// 立即发送 Command+C，让前台 App 把选中内容写入剪贴板。
    static func copyFromFrontmostApp() {
        postCommand(keyCode: CGKeyCode(kVK_ANSI_C))
    }

    private static func postCommand(keyCode: CGKeyCode) {
        // privateState：不继承用户此刻按住的修饰键（例如触发快捷键时的 Option），只带 Command。
        let source = CGEventSource(stateID: .privateState)
        source?.setLocalEventsFilterDuringSuppressionState(
            [.permitLocalMouseEvents, .permitSystemDefinedEvents],
            state: .eventSuppressionStateSuppressionInterval
        )

        let keyDown = CGEvent(keyboardEventSource: source, virtualKey: keyCode, keyDown: true)
        let keyUp = CGEvent(keyboardEventSource: source, virtualKey: keyCode, keyDown: false)
        keyDown?.flags = .maskCommand
        keyUp?.flags = .maskCommand
        keyDown?.post(tap: .cgAnnotatedSessionEventTap)
        keyUp?.post(tap: .cgAnnotatedSessionEventTap)
    }
}
