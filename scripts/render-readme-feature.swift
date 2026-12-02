// render-readme-feature.swift — draws public marketing annotations around an actual native soap-bubble demonstration screenshot.
// This offline documentation tool never opens settings, providers, microphones or the clipboard.
import AppKit

/// Renders the real capture with vector typography, arrows and explicit privacy boundaries.
@MainActor func render() throws {
    let root = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
    guard let capture = NSImage(contentsOf: root.appendingPathComponent("img/readme-bubble-chat.png")) else { fatalError("Capture missing") }
    guard let second = NSImage(contentsOf: root.appendingPathComponent("img/readme-bubble-second.png")) else { fatalError("Second capture missing") }
    let width: CGFloat = 1600, height: CGFloat = 1120
    let artwork = NSImage(size: NSSize(width: width, height: height))
    artwork.lockFocus()
    NSColor(calibratedRed: 0.035, green: 0.06, blue: 0.11, alpha: 1).setFill()
    NSRect(x: 0, y: 0, width: width, height: height).fill()
    /// Places a line of copy using top-origin layout coordinates.
    func text(_ value: String, _ x: CGFloat, _ top: CGFloat, _ size: CGFloat, _ color: NSColor, bold: Bool = false) {
        (value as NSString).draw(at: NSPoint(x: x, y: height - top - size * 1.25), withAttributes: [.font: bold ? NSFont.boldSystemFont(ofSize: size) : NSFont.systemFont(ofSize: size), .foregroundColor: color])
    }
    /// Draws a curved callout arrow with a filled head toward an actual app control.
    func arrow(_ start: CGPoint, _ end: CGPoint, _ color: NSColor) {
        let a = CGPoint(x: start.x, y: height - start.y), b = CGPoint(x: end.x, y: height - end.y)
        color.setStroke(); color.setFill()
        let line = NSBezierPath(); line.lineWidth = 4; line.move(to: a)
        line.curve(to: b, controlPoint1: CGPoint(x: a.x + (b.x-a.x)*0.45, y: a.y), controlPoint2: CGPoint(x: b.x, y: a.y))
        line.stroke()
        let angle = atan2(b.y-a.y, b.x-a.x)
        let head = NSBezierPath(); head.move(to: b)
        for offset in [CGFloat(-0.45), CGFloat(0.45)] { head.line(to: CGPoint(x: b.x - 19*cos(angle+offset), y: b.y - 19*sin(angle+offset))) }
        head.close(); head.fill()
    }
    let mint = NSColor(calibratedRed: 0.35, green: 0.95, blue: 0.76, alpha: 1)
    let blue = NSColor(calibratedRed: 0.4, green: 0.72, blue: 1, alpha: 1)
    let amber = NSColor(calibratedRed: 1, green: 0.75, blue: 0.37, alpha: 1)
    text("ForgetfulChat", 60, 35, 54, .white, bold: true)
    text("Think freely. Keep what matters. Forget the rest.", 62, 105, 28, mint)
    // Crop only the window title bar, excluding the OS recording badge; preserve app content and aspect ratio.
    let source = NSRect(x: 0, y: 0, width: capture.size.width, height: capture.size.height * (1022.0 / 1050.0))
    let shownHeight = 782 * source.height / source.width
    capture.draw(in: NSRect(x: 500, y: height - 165 - shownHeight, width: 782, height: shownHeight), from: source, operation: .sourceOver, fraction: 1)
    // This inset is the second actual generated image, cropped from the separately verified native chat capture.
    let secondImage = NSRect(x: second.size.width * 257 / 1085, y: second.size.height * 241 / 1050,
                             width: second.size.width * 500 / 1085, height: second.size.height * 500 / 1050)
    second.draw(in: NSRect(x: 1300, y: height - 610 - 240, width: 240, height: 240), from: secondImage, operation: .sourceOver, fraction: 1)
    text("Generated picture", 1300, 865, 18, amber)
    text("IN MEMORY.", 60, 245, 34, mint, bold: true)
    text("BY DESIGN.", 60, 287, 34, mint, bold: true)
    text("No automatic chat history.", 60, 351, 22, .white)
    text("Quit to forget the session.", 60, 386, 22, .white)
    text("Save or export when you choose.", 60, 421, 20, .lightGray)
    arrow(CGPoint(x: 435, y: 310), CGPoint(x: 600, y: 245), mint)
    text("MAKE PICTURES", 1300, 420, 24, amber, bold: true)
    text("Turn ideas into images.", 1300, 462, 19, .white)
    text("Use your image provider.", 1300, 493, 19, .white)
    arrow(CGPoint(x: 1370, y: 545), CGPoint(x: 825, y: 700), amber)
    text("GIVE IDEAS", 60, 740, 32, blue, bold: true)
    text("A VOICE.", 60, 780, 32, blue, bold: true)
    text("Hear replies. Dictate questions.", 60, 843, 22, .white)
    text("Or talk in Voice Mode.", 60, 878, 22, .white)
    arrow(CGPoint(x: 438, y: 930), CGPoint(x: 710, y: 895), blue)
    text("YOUR MODELS. YOUR PROVIDERS. YOUR MAC.", 530, 1010, 24, .white, bold: true)
    text("App-controlled chat storage is RAM-only. Settings and explicit saves persist; OS and provider retention are separate.", 60, 1070, 17, .lightGray)
    artwork.unlockFocus()
    guard let tiff = artwork.tiffRepresentation, let bitmap = NSBitmapImageRep(data: tiff), let png = bitmap.representation(using: .png, properties: [:]) else { fatalError("PNG rendering failed") }
    try png.write(to: root.appendingPathComponent("img/readme-features.png"))
}
try MainActor.assumeIsolated { try render() }
