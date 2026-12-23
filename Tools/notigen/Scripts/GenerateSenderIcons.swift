import AppKit
import Foundation

enum Mark { case bell, envelope, chat }

func draw(_ mark: Mark, size: CGFloat) -> Data {
    let image = NSImage(size: NSSize(width: size, height: size))
    image.lockFocus()
    let scale = size / 1024
    NSGraphicsContext.current?.cgContext.scaleBy(x: scale, y: scale)
    let inset: CGFloat = 44
    let tile = NSBezierPath(roundedRect: NSRect(x: inset, y: inset, width: 936, height: 936), xRadius: 210, yRadius: 210)
    let color: NSColor
    switch mark {
    case .bell: color = NSColor(calibratedRed: 0.16, green: 0.40, blue: 0.88, alpha: 1)
    case .envelope: color = NSColor(calibratedRed: 0.08, green: 0.62, blue: 0.78, alpha: 1)
    case .chat: color = NSColor(calibratedRed: 0.24, green: 0.68, blue: 0.42, alpha: 1)
    }
    color.setFill()
    tile.fill()
    NSColor.white.setStroke()
    NSColor.white.setFill()
    switch mark {
    case .bell:
        let path = NSBezierPath()
        path.lineWidth = 52
        path.lineCapStyle = .round
        path.lineJoinStyle = .round
        path.move(to: NSPoint(x: 270, y: 340))
        path.curve(to: NSPoint(x: 754, y: 340), controlPoint1: NSPoint(x: 300, y: 610), controlPoint2: NSPoint(x: 724, y: 610))
        path.line(to: NSPoint(x: 810, y: 260))
        path.line(to: NSPoint(x: 214, y: 260))
        path.close()
        path.stroke()
        let clapper = NSBezierPath(ovalIn: NSRect(x: 444, y: 174, width: 136, height: 96))
        clapper.fill()
        let top = NSBezierPath(ovalIn: NSRect(x: 465, y: 758, width: 94, height: 94))
        top.fill()
    case .envelope:
        let box = NSBezierPath(roundedRect: NSRect(x: 190, y: 310, width: 644, height: 430), xRadius: 54, yRadius: 54)
        box.lineWidth = 54
        box.stroke()
        let flap = NSBezierPath()
        flap.lineWidth = 50
        flap.lineCapStyle = .round
        flap.move(to: NSPoint(x: 230, y: 690))
        flap.line(to: NSPoint(x: 512, y: 465))
        flap.line(to: NSPoint(x: 794, y: 690))
        flap.stroke()
    case .chat:
        let bubble = NSBezierPath(roundedRect: NSRect(x: 190, y: 320, width: 644, height: 420), xRadius: 150, yRadius: 150)
        bubble.lineWidth = 48
        bubble.stroke()
        let tail = NSBezierPath()
        tail.lineWidth = 48
        tail.lineCapStyle = .round
        tail.lineJoinStyle = .round
        tail.move(to: NSPoint(x: 350, y: 330))
        tail.line(to: NSPoint(x: 300, y: 235))
        tail.line(to: NSPoint(x: 475, y: 330))
        tail.stroke()
        for x in [390.0, 512.0, 634.0] { NSBezierPath(ovalIn: NSRect(x: x - 30, y: 505, width: 60, height: 60)).fill() }
    }
    image.unlockFocus()
    guard let tiff = image.tiffRepresentation,
          let bitmap = NSBitmapImageRep(data: tiff),
          let data = bitmap.representation(using: .png, properties: [:]) else { fatalError("could not encode icon") }
    return data
}

let output = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
let definitions: [(String, Mark)] = [("NotiGen Default", .bell), ("NotiGen Mail", .envelope), ("NotiGen Chat", .chat)]
let sizes: [(Int, String)] = [
    (16, "icon_16x16.png"), (32, "icon_16x16@2x.png"),
    (32, "icon_32x32.png"), (64, "icon_32x32@2x.png"),
    (128, "icon_128x128.png"), (256, "icon_128x128@2x.png"),
    (256, "icon_256x256.png"), (512, "icon_256x256@2x.png"),
    (512, "icon_512x512.png"), (1024, "icon_512x512@2x.png")
]
for (name, mark) in definitions {
    let iconset = output.appendingPathComponent("\(name).iconset", isDirectory: true)
    if FileManager.default.fileExists(atPath: iconset.path) { try FileManager.default.removeItem(at: iconset) }
    try FileManager.default.createDirectory(at: iconset, withIntermediateDirectories: true)
    for (pixels, filename) in sizes {
        let file = iconset.appendingPathComponent(filename)
        try draw(mark, size: CGFloat(pixels)).write(to: file)
    }
    let icns = output.appendingPathComponent("\(name).icns")
    if FileManager.default.fileExists(atPath: icns.path) { try FileManager.default.removeItem(at: icns) }
    let process = Process()
    process.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
    process.arguments = ["-c", "icns", iconset.path, "-o", icns.path]
    try process.run()
    process.waitUntilExit()
    guard process.terminationStatus == 0 else { fatalError("iconutil failed for \(name)") }
    try FileManager.default.removeItem(at: iconset)
}
