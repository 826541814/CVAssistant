import AppKit

enum StatusItemIconFactory {
    static func makeIcon(isPaused: Bool) -> NSImage {
        let image = NSImage(size: NSSize(width: 18, height: 18))
        image.lockFocus()

        NSColor.black.setStroke()
        NSColor.black.setFill()

        let boardRect = NSRect(x: 4, y: 2.5, width: 10, height: 13)
        let board = NSBezierPath(roundedRect: boardRect, xRadius: 2, yRadius: 2)
        board.lineWidth = 1.5
        board.stroke()

        let clip = NSBezierPath(roundedRect: NSRect(x: 6.2, y: 13.2, width: 5.6, height: 2.8), xRadius: 1.2, yRadius: 1.2)
        clip.fill()

        for y in [10.7, 8.2, 5.7] {
            let line = NSBezierPath()
            line.move(to: NSPoint(x: 6.2, y: y))
            line.line(to: NSPoint(x: 11.8, y: y))
            line.lineCapStyle = .round
            line.lineWidth = 1.2
            line.stroke()
        }

        if isPaused {
            NSBezierPath(roundedRect: NSRect(x: 10.7, y: 1.8, width: 1.5, height: 5), xRadius: 0.7, yRadius: 0.7).fill()
            NSBezierPath(roundedRect: NSRect(x: 13.4, y: 1.8, width: 1.5, height: 5), xRadius: 0.7, yRadius: 0.7).fill()
        }

        image.unlockFocus()
        image.isTemplate = true
        image.accessibilityDescription = isPaused ? "剪贴板记录已暂停" : "剪贴板历史"
        return image
    }
}
