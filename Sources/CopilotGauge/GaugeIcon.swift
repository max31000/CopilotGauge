import AppKit

/// Renders the 18x18pt ring icon shown in the menu bar.
enum GaugeIcon {
    enum State: Equatable {
        /// No data yet and no usable quota info (e.g. first launch error).
        case unknown
        /// Primary quota is unlimited on this plan.
        case unlimited(stale: Bool)
        /// Normal gauge: percent remaining, 0...100.
        case quota(percent: Double, stale: Bool)
    }

    private static let size = NSSize(width: 18, height: 18)
    private static let lineWidth: CGFloat = 2.5

    // GitHub Octicon "copilot" (16x16 viewBox), used as the center mark.
    private static let copilotGlyphPath1 = "M7.998 15.035c-4.562 0-7.873-2.914-7.998-3.749V9.338c.085-.628.677-1.686 1.588-2.065.013-.07.024-.143.036-.218.029-.183.06-.384.126-.612-.201-.508-.254-1.084-.254-1.656 0-.87.128-1.769.693-2.484.579-.733 1.494-1.124 2.724-1.261 1.206-.134 2.262.034 2.944.765.05.053.096.108.139.165.044-.057.094-.112.143-.165.682-.731 1.738-.899 2.944-.765 1.23.137 2.145.528 2.724 1.261.566.715.693 1.614.693 2.484 0 .572-.053 1.148-.254 1.656.066.228.098.429.126.612.012.076.024.148.037.218.924.385 1.522 1.471 1.591 2.095v1.872c0 .766-3.351 3.795-8.002 3.795Zm0-1.485c2.28 0 4.584-1.11 5.002-1.433V7.862l-.023-.116c-.49.21-1.075.291-1.727.291-1.146 0-2.059-.327-2.71-.991A3.222 3.222 0 0 1 8 6.303a3.24 3.24 0 0 1-.544.743c-.65.664-1.563.991-2.71.991-.652 0-1.236-.081-1.727-.291l-.023.116v4.255c.419.323 2.722 1.433 5.002 1.433ZM6.762 2.83c-.193-.206-.637-.413-1.682-.297-1.019.113-1.479.404-1.713.7-.247.312-.369.789-.369 1.554 0 .793.129 1.171.308 1.371.162.181.519.379 1.442.379.853 0 1.339-.235 1.638-.54.315-.322.527-.827.617-1.553.117-.935-.037-1.395-.241-1.614Zm4.155-.297c-1.044-.116-1.488.091-1.681.297-.204.219-.359.679-.242 1.614.091.726.303 1.231.618 1.553.299.305.784.54 1.638.54.922 0 1.28-.198 1.442-.379.179-.2.308-.578.308-1.371 0-.765-.123-1.242-.37-1.554-.233-.296-.693-.587-1.713-.7Z"
    private static let copilotGlyphPath2 = "M6.25 9.037a.75.75 0 0 1 .75.75v1.501a.75.75 0 0 1-1.5 0V9.787a.75.75 0 0 1 .75-.75Zm4.25.75v1.501a.75.75 0 0 1-1.5 0V9.787a.75.75 0 0 1 1.5 0Z"
    private static let copilotGlyphViewBoxSize: CGFloat = 16

    /// Square region at the center of the icon the Copilot mark is drawn into.
    private static let markBox: NSRect = {
        let side = size.width * 0.6
        let origin = NSPoint(x: (size.width - side) / 2, y: (size.height - side) / 2)
        return NSRect(origin: origin, size: NSSize(width: side, height: side))
    }()


    static func render(_ state: State, showCopilotMark: Bool = false) -> NSImage {
        let image = NSImage(size: size, flipped: false) { rect in
            let ringRect = rect.insetBy(dx: lineWidth / 2, dy: lineWidth / 2)

            let track = NSBezierPath(ovalIn: ringRect)
            track.lineWidth = lineWidth
            NSColor.tertiaryLabelColor.setStroke()
            track.stroke()

            switch state {
            case .unknown:
                drawCentered("!", fontSize: 12, weight: .bold, color: .systemGray, in: rect)

            case let .unlimited(stale):
                drawCentered("∞", fontSize: 12, weight: .semibold, color: .secondaryLabelColor, in: rect)
                if stale {
                    drawStaleBadge(in: rect)
                }

            case let .quota(percent, stale):
                drawArc(percent: percent, ringRect: ringRect, center: NSPoint(x: rect.midX, y: rect.midY))
                if showCopilotMark {
                    drawCopilotMark(color: .white)
                }
                if stale {
                    drawStaleBadge(in: rect)
                }
            }

            return true
        }
        image.isTemplate = false
        return image
    }

    private static func drawArc(percent: Double, ringRect: NSRect, center: NSPoint) {
        let fraction = max(0, min(1, percent / 100))
        guard fraction > 0 else { return }

        let color: NSColor
        switch percent {
        case ..<20: color = .systemRed
        case ..<50: color = .systemYellow
        default: color = .systemGreen
        }

        let radius = ringRect.width / 2
        let startAngle: CGFloat = 90
        let endAngle = startAngle - 360 * CGFloat(fraction)

        let arc = NSBezierPath()
        arc.appendArc(withCenter: center, radius: radius, startAngle: startAngle, endAngle: endAngle, clockwise: true)
        arc.lineWidth = lineWidth
        arc.lineCapStyle = .round
        color.setStroke()
        arc.stroke()
    }

    /// Draws the Octicon "copilot" glyph (16x16 viewBox, two subpaths) into
    /// `markBox`, mapping SVG's y-down coordinates to AppKit's y-up.
    private static func drawCopilotMark(color: NSColor) {
        let scale = markBox.width / copilotGlyphViewBoxSize
        func transform(_ p: CGPoint) -> CGPoint {
            CGPoint(x: markBox.minX + p.x * scale, y: markBox.minY + (copilotGlyphViewBoxSize - p.y) * scale)
        }
        color.setFill()
        for d in [copilotGlyphPath1, copilotGlyphPath2] {
            SVGPath.path(from: d, transform: transform).fill()
        }
    }

    /// Small "!" in the bottom-right corner indicating the data is stale.
    private static func drawStaleBadge(in rect: NSRect) {
        let badgeRect = NSRect(x: rect.maxX - 8, y: rect.minY, width: 8, height: 8)
        let badge = NSBezierPath(ovalIn: badgeRect)
        NSColor.windowBackgroundColor.setFill()
        badge.fill()
        drawCentered("!", fontSize: 7, weight: .heavy, color: .systemOrange, in: badgeRect)
    }

    private static func drawCentered(_ string: String, fontSize: CGFloat, weight: NSFont.Weight, color: NSColor, in rect: NSRect) {
        let attrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: fontSize, weight: weight),
            .foregroundColor: color,
        ]
        let textSize = string.size(withAttributes: attrs)
        let origin = NSPoint(x: rect.midX - textSize.width / 2, y: rect.midY - textSize.height / 2)
        string.draw(at: origin, withAttributes: attrs)
    }
}
