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

    static func render(_ state: State) -> NSImage {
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
