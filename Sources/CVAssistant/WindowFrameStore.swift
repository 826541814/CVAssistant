import AppKit

@MainActor
enum WindowFrameStore {
    private static let minimumVisibleSize = NSSize(width: 80, height: 80)

    static func restore(_ window: NSWindow, named name: String) {
        guard let frameString = UserDefaults.standard.string(forKey: key(for: name)) else {
            window.center()
            return
        }

        let frame = NSRectFromString(frameString)
        guard isUsable(frame: frame, for: window),
              isVisibleOnCurrentScreens(frame)
        else {
            window.center()
            return
        }

        window.setFrame(frame, display: false)
    }

    static func save(_ window: NSWindow, named name: String) {
        guard window.frame.width > 0, window.frame.height > 0 else { return }
        UserDefaults.standard.set(NSStringFromRect(window.frame), forKey: key(for: name))
    }

    private static func key(for name: String) -> String {
        "CVAssistant.windowFrame.\(name)"
    }

    private static func isUsable(frame: NSRect, for window: NSWindow) -> Bool {
        frame.width >= window.minSize.width && frame.height >= window.minSize.height
    }

    private static func isVisibleOnCurrentScreens(_ frame: NSRect) -> Bool {
        NSScreen.screens.contains { screen in
            let intersection = screen.visibleFrame.intersection(frame)
            return intersection.width >= minimumVisibleSize.width &&
                intersection.height >= minimumVisibleSize.height
        }
    }
}
