import AppKit

/// 菜单栏 App 默认没有主菜单，导致输入框里 Command+C/V/X/A/Z 无效。
/// 这里装一个不可见的标准主菜单，让这些快捷键按系统惯例发给当前输入框。
@MainActor
enum MainMenuBuilder {
    static func install() {
        let mainMenu = NSMenu()
        mainMenu.addItem(submenuItem(title: "CVAssistant", items: [
            NSMenuItem(title: "关闭窗口", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        ]))
        mainMenu.addItem(submenuItem(title: "编辑", items: editItems()))
        NSApp.mainMenu = mainMenu
    }

    private static func editItems() -> [NSMenuItem] {
        let redo = NSMenuItem(title: "重做", action: Selector(("redo:")), keyEquivalent: "z")
        redo.keyEquivalentModifierMask = [.command, .shift]
        return [
            NSMenuItem(title: "撤销", action: Selector(("undo:")), keyEquivalent: "z"),
            redo,
            .separator(),
            NSMenuItem(title: "剪切", action: #selector(NSText.cut(_:)), keyEquivalent: "x"),
            NSMenuItem(title: "复制", action: #selector(NSText.copy(_:)), keyEquivalent: "c"),
            NSMenuItem(title: "粘贴", action: #selector(NSText.paste(_:)), keyEquivalent: "v"),
            NSMenuItem(title: "全选", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        ]
    }

    private static func submenuItem(title: String, items: [NSMenuItem]) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        let submenu = NSMenu(title: title)
        items.forEach(submenu.addItem)
        item.submenu = submenu
        return item
    }
}
