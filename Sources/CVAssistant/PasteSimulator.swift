import AppKit
import ApplicationServices
import Carbon

/// 向当前前台 App 模拟 Command+V。需要“辅助功能”权限。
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
            postCommandV()
        }
    }

    private static func postCommandV() {
        let source = CGEventSource(stateID: .combinedSessionState)
        // 发送期间屏蔽本机键盘/鼠标事件干扰，避免用户按住的修饰键混入。
        source?.setLocalEventsFilterDuringSuppressionState(
            [.permitLocalMouseEvents, .permitSystemDefinedEvents],
            state: .eventSuppressionStateSuppressionInterval
        )

        let keyCode = CGKeyCode(kVK_ANSI_V)
        let keyDown = CGEvent(keyboardEventSource: source, virtualKey: keyCode, keyDown: true)
        let keyUp = CGEvent(keyboardEventSource: source, virtualKey: keyCode, keyDown: false)
        keyDown?.flags = .maskCommand
        keyUp?.flags = .maskCommand
        keyDown?.post(tap: .cgAnnotatedSessionEventTap)
        keyUp?.post(tap: .cgAnnotatedSessionEventTap)
    }
}
