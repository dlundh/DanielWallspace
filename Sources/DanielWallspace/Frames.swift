import AppKit

/// Borders drawn over the wallpaper on the desktop.
enum FrameStyle: String, Codable, CaseIterable {
    case none, rounded, gallery, cinema, vignette
    var title: String {
        switch self {
        case .none: "None"
        case .rounded: "Rounded window"
        case .gallery: "Gallery mat"
        case .cinema: "Wide screen"
        case .vignette: "Soft edges"
        }
    }
}

/// The desktop window's content: the wallpaper with an optional static frame on top.
final class StageView: NSView {
    private let overlay = FrameOverlay()
    init(_ wallpaper: NSView) {
        super.init(frame: .zero)
        for view in [wallpaper, overlay] {
            view.frame = bounds
            view.autoresizingMask = [.width, .height]
            addSubview(view)
        }
    }
    required init?(coder: NSCoder) { fatalError() }
    var style: FrameStyle {
        get { overlay.style }
        set { if overlay.style != newValue { overlay.style = newValue } }
    }
}

final class FrameOverlay: NSView {
    var style = FrameStyle.none { didSet { isHidden = style == .none; needsDisplay = true } }

    override func viewDidChangeEffectiveAppearance() { needsDisplay = true }

    override func draw(_ dirty: NSRect) {
        let dark = effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
        let b = bounds
        switch style {
        case .none: break
        case .rounded:
            mat(NSColor(white: dark ? 0.07 : 0.93, alpha: 1), NSBezierPath(roundedRect: b.insetBy(dx: 26, dy: 26), xRadius: 30, yRadius: 30))
        case .gallery:
            let edge = min(b.width, b.height) * 0.075
            let hole = b.insetBy(dx: edge, dy: edge)
            mat(dark ? NSColor(red: 0.14, green: 0.13, blue: 0.12, alpha: 1) : NSColor(red: 0.96, green: 0.95, blue: 0.92, alpha: 1), NSBezierPath(rect: hole))
            NSColor(white: dark ? 0.45 : 0.62, alpha: 1).setStroke()
            let line = NSBezierPath(rect: hole.insetBy(dx: -9, dy: -9)); line.lineWidth = 1.5; line.stroke()
        case .cinema:
            let bar = max((b.height - b.width / 2.2) / 2, b.height * 0.06)
            NSColor.black.setFill()
            NSRect(x: 0, y: 0, width: b.width, height: bar).fill()
            NSRect(x: 0, y: b.height - bar, width: b.width, height: bar).fill()
        case .vignette:
            NSGradient(colorsAndLocations: (.clear, 0), (.clear, 0.5), (NSColor(white: 0, alpha: 0.62), 1))?
                .draw(in: NSBezierPath(rect: b), relativeCenterPosition: .zero)
        }
    }

    private func mat(_ color: NSColor, _ hole: NSBezierPath) {
        let path = NSBezierPath(rect: bounds)
        path.append(hole)
        path.windingRule = .evenOdd
        color.setFill()
        path.fill()
    }
}
