import AppKit

/// The menu bar mark: the "angle" icon from ProIcons (https://github.com/ProCode-Software/proicons),
/// MIT licence, copyright (c) 2025 ProCode. See ThirdParty/ProIcons-LICENSE.txt.
/// It stands for the lid's angle. While work is in the sandbox, a small activity spinner turns
/// in the icon's open corner: eight spokes fading round, stepped by `phase`.
/// It is a template image, so macOS tints it for light and dark menu bars.
enum MenuBarGlyph {
    enum State: Hashable {
        case home      // everything is on this Mac
        case away      // handing over, on the Sprite, or coming back
    }

    /// Steps in one turn of the spinner, and how long each step shows.
    static let spinnerSteps = 8
    static let spinnerStep: TimeInterval = 0.1

    /// The spinner's step at a given moment, for animating the away state.
    static func phase(at date: Date) -> Int {
        Int(date.timeIntervalSinceReferenceDate / spinnerStep) % spinnerSteps
    }

    static func image(_ state: State, phase: Int = 0) -> NSImage {
        let key = Key(state: state, phase: state == .away ? phase % spinnerSteps : 0)
        if let cached = cache[key] { return cached }
        // Flipped, so the icon's own coordinates (y down, 24-unit grid) can be used as they are.
        let image = NSImage(size: NSSize(width: points, height: points), flipped: true) { _ in
            let scale = NSAffineTransform()
            scale.scale(by: points / 24)
            scale.concat()
            draw(key)
            return true
        }
        image.isTemplate = true
        cache[key] = image
        return image
    }

    private struct Key: Hashable {
        let state: State
        let phase: Int
    }

    private static let points: CGFloat = 18
    private static var cache: [Key: NSImage] = [:]

    private static func draw(_ key: Key) {
        NSColor.black.set()
        let k: CGFloat = 0.5523   // control-point distance for a quarter circle, per unit radius

        // The icon, as published:
        //   M4.25 4.25 v12.5 a3 3 0 0 0 3 3 h12.5
        //   M4.25 10.356 h.394 a9 9 0 0 1 9 9 v.394
        let icon = NSBezierPath()
        icon.lineWidth = 1.5
        icon.lineCapStyle = .round
        icon.lineJoinStyle = .round
        icon.move(to: NSPoint(x: 4.25, y: 4.25))
        icon.line(to: NSPoint(x: 4.25, y: 16.75))
        icon.curve(to: NSPoint(x: 7.25, y: 19.75),
                   controlPoint1: NSPoint(x: 4.25, y: 16.75 + 3 * k),
                   controlPoint2: NSPoint(x: 7.25 - 3 * k, y: 19.75))
        icon.line(to: NSPoint(x: 19.75, y: 19.75))
        icon.move(to: NSPoint(x: 4.25, y: 10.356))
        icon.line(to: NSPoint(x: 4.644, y: 10.356))
        icon.curve(to: NSPoint(x: 13.644, y: 19.356),
                   controlPoint1: NSPoint(x: 4.644 + 9 * k, y: 10.356),
                   controlPoint2: NSPoint(x: 13.644, y: 19.356 - 9 * k))
        icon.line(to: NSPoint(x: 13.644, y: 19.75))
        icon.stroke()

        if key.state == .away {
            // Our addition: a spinner in the icon's open corner. The brightest spoke leads, the
            // rest fade behind it; each step moves the lead one spoke clockwise. Template images
            // keep alpha, so the fade survives macOS tinting the icon.
            let centre = NSPoint(x: 17.6, y: 6.2)
            for i in 0..<spinnerSteps {
                let angle = (Double(i) / Double(spinnerSteps)) * 2 * .pi - .pi / 2
                let behind = (key.phase - i + spinnerSteps) % spinnerSteps
                let spoke = NSBezierPath()
                spoke.lineWidth = 1.15
                spoke.lineCapStyle = .round
                spoke.move(to: NSPoint(x: centre.x + 1.7 * cos(angle), y: centre.y + 1.7 * sin(angle)))
                spoke.line(to: NSPoint(x: centre.x + 3.6 * cos(angle), y: centre.y + 3.6 * sin(angle)))
                NSColor.black.withAlphaComponent(1.0 - 0.11 * Double(behind)).set()
                spoke.stroke()
            }
        }
    }
}
