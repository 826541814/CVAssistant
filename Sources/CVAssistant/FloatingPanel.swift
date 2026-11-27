import AppKit

/// 不激活 App 的浮动面板：可以接收键盘输入（搜索、方向键），
/// 但不会把前台 App 切换为 CVAssistant，原 App 的焦点保持不变。
final class FloatingPanel: NSPanel {
    init(contentRect: NSRect, resizable: Bool = true) {
        var styleMask: NSWindow.StyleMask = [.titled, .closable, .fullSizeContentView, .nonactivatingPanel]
        if resizable {
            styleMask.insert(.resizable)
        }
        // .nonactivatingPanel 必须在初始化时设置，事后修改不会完全生效。
        super.init(contentRect: contentRect, styleMask: styleMask, backing: .buffered, defer: false)
        isFloatingPanel = true
        level = .floating
        hidesOnDeactivate = false
        becomesKeyOnlyIfNeeded = false
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient]
    }

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
}
