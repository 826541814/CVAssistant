import AppKit
import Foundation

let fileManager = FileManager.default
let projectRoot = URL(fileURLWithPath: fileManager.currentDirectoryPath)
let assetsDirectory = projectRoot.appendingPathComponent("Assets", isDirectory: true)
let iconsetDirectory = projectRoot.appendingPathComponent(".build/CVAssistant.iconset", isDirectory: true)
let iconOutputURL = assetsDirectory.appendingPathComponent("CVAssistant.icns")
let previewOutputURL = assetsDirectory.appendingPathComponent("CVAssistant-Icon-1024.png")

try fileManager.createDirectory(at: assetsDirectory, withIntermediateDirectories: true)
try? fileManager.removeItem(at: iconsetDirectory)
try fileManager.createDirectory(at: iconsetDirectory, withIntermediateDirectories: true)

let specs: [(name: String, pixels: Int)] = [
    ("icon_16x16.png", 16),
    ("icon_16x16@2x.png", 32),
    ("icon_32x32.png", 32),
    ("icon_32x32@2x.png", 64),
    ("icon_128x128.png", 128),
    ("icon_128x128@2x.png", 256),
    ("icon_256x256.png", 256),
    ("icon_256x256@2x.png", 512),
    ("icon_512x512.png", 512),
    ("icon_512x512@2x.png", 1024)
]

func color(_ red: CGFloat, _ green: CGFloat, _ blue: CGFloat, _ alpha: CGFloat = 1) -> NSColor {
    NSColor(calibratedRed: red / 255, green: green / 255, blue: blue / 255, alpha: alpha)
}

func drawIcon(size: Int) -> NSBitmapImageRep {
    let canvas = CGFloat(size)
    let image = NSBitmapImageRep(
        bitmapDataPlanes: nil,
        pixelsWide: size,
        pixelsHigh: size,
        bitsPerSample: 8,
        samplesPerPixel: 4,
        hasAlpha: true,
        isPlanar: false,
        colorSpaceName: .deviceRGB,
        bytesPerRow: 0,
        bitsPerPixel: 0
    )!

    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: image)

    let fullRect = NSRect(x: 0, y: 0, width: canvas, height: canvas)
    NSColor.clear.setFill()
    fullRect.fill()

    let backgroundInset = canvas * 0.045
    let backgroundRect = fullRect.insetBy(dx: backgroundInset, dy: backgroundInset)
    let backgroundPath = NSBezierPath(
        roundedRect: backgroundRect,
        xRadius: canvas * 0.205,
        yRadius: canvas * 0.205
    )
    NSGradient(colors: [
        color(29, 111, 216),
        color(38, 183, 171),
        color(66, 109, 226)
    ])!.draw(in: backgroundPath, angle: 135)

    color(2, 31, 62, 0.16).setFill()
    NSBezierPath(
        roundedRect: NSRect(
            x: canvas * 0.195,
            y: canvas * 0.145,
            width: canvas * 0.64,
            height: canvas * 0.72
        ),
        xRadius: canvas * 0.11,
        yRadius: canvas * 0.11
    ).fill()

    let boardRect = NSRect(
        x: canvas * 0.18,
        y: canvas * 0.18,
        width: canvas * 0.64,
        height: canvas * 0.72
    )
    let boardPath = NSBezierPath(
        roundedRect: boardRect,
        xRadius: canvas * 0.105,
        yRadius: canvas * 0.105
    )
    color(250, 253, 255).setFill()
    boardPath.fill()

    color(15, 62, 101, 0.10).setStroke()
    boardPath.lineWidth = max(1, canvas * 0.012)
    boardPath.stroke()

    let clipRect = NSRect(
        x: canvas * 0.35,
        y: canvas * 0.745,
        width: canvas * 0.30,
        height: canvas * 0.13
    )
    let clipPath = NSBezierPath(
        roundedRect: clipRect,
        xRadius: canvas * 0.055,
        yRadius: canvas * 0.055
    )
    color(26, 94, 189).setFill()
    clipPath.fill()

    let ringRect = NSRect(
        x: canvas * 0.438,
        y: canvas * 0.815,
        width: canvas * 0.124,
        height: canvas * 0.076
    )
    let ringPath = NSBezierPath(ovalIn: ringRect)
    color(236, 248, 255).setFill()
    ringPath.fill()

    let lineColor = color(36, 122, 157, 0.42)
    lineColor.setFill()
    for index in 0..<3 {
        let y = canvas * (0.61 - CGFloat(index) * 0.115)
        let width = canvas * (index == 2 ? 0.38 : 0.46)
        NSBezierPath(
            roundedRect: NSRect(
                x: canvas * 0.28,
                y: y,
                width: width,
                height: max(3, canvas * 0.034)
            ),
            xRadius: canvas * 0.017,
            yRadius: canvas * 0.017
        ).fill()
    }

    let mark = NSBezierPath()
    mark.move(to: NSPoint(x: canvas * 0.32, y: canvas * 0.315))
    mark.line(to: NSPoint(x: canvas * 0.435, y: canvas * 0.235))
    mark.line(to: NSPoint(x: canvas * 0.675, y: canvas * 0.475))
    mark.lineCapStyle = .round
    mark.lineJoinStyle = .round
    mark.lineWidth = max(4, canvas * 0.064)
    color(24, 111, 207).setStroke()
    mark.stroke()

    let label = "CV"
    let fontSize = canvas * 0.15
    let paragraph = NSMutableParagraphStyle()
    paragraph.alignment = .right
    let attributes: [NSAttributedString.Key: Any] = [
        .font: NSFont.systemFont(ofSize: fontSize, weight: .heavy),
        .foregroundColor: color(14, 57, 96),
        .paragraphStyle: paragraph
    ]
    label.draw(
        in: NSRect(x: canvas * 0.31, y: canvas * 0.515, width: canvas * 0.40, height: canvas * 0.19),
        withAttributes: attributes
    )

    NSGraphicsContext.restoreGraphicsState()
    return image
}

func writePNG(_ image: NSBitmapImageRep, to url: URL) throws {
    guard let data = image.representation(using: .png, properties: [:]) else {
        throw NSError(domain: "CVAssistantIcon", code: 1, userInfo: [NSLocalizedDescriptionKey: "PNG 编码失败"])
    }
    try data.write(to: url)
}

for spec in specs {
    try writePNG(drawIcon(size: spec.pixels), to: iconsetDirectory.appendingPathComponent(spec.name))
}
try writePNG(drawIcon(size: 1024), to: previewOutputURL)

let process = Process()
process.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
process.arguments = ["-c", "icns", iconsetDirectory.path, "-o", iconOutputURL.path]
try process.run()
process.waitUntilExit()

if process.terminationStatus != 0 {
    throw NSError(domain: "CVAssistantIcon", code: Int(process.terminationStatus), userInfo: [NSLocalizedDescriptionKey: "iconutil 生成 icns 失败"])
}

print("已生成 \(iconOutputURL.path)")
