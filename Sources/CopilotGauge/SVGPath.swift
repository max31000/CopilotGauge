import AppKit

/// Minimal SVG path-data ("d" attribute) parser, just enough to turn an
/// Octicon glyph into an `NSBezierPath`.
enum SVGPath {
    private struct ArcSegment {
        let cp1: CGPoint
        let cp2: CGPoint
        let end: CGPoint
    }

    /// Scans an SVG path `d` string into command letters and numbers.
    /// Numbers may be separated by commas, whitespace, or run together via
    /// a leading sign/decimal point (e.g. "1.5.5" -> 1.5, .5), as is common
    /// in minified SVGs. Arc flags (0/1) are expected to be whitespace- or
    /// comma-separated from neighboring numbers.
    private struct PathScanner {
        let chars: [Character]
        var index = 0

        init(_ s: String) { chars = Array(s) }

        mutating func skipSeparators() {
            while index < chars.count, chars[index] == " " || chars[index] == "," || chars[index] == "\n" || chars[index] == "\t" || chars[index] == "\r" {
                index += 1
            }
        }

        var isAtEnd: Bool {
            var copy = self
            copy.skipSeparators()
            return copy.index >= copy.chars.count
        }

        /// Consumes and returns the next command letter, or nil if the next
        /// non-separator character is part of a number (implicit repeat of
        /// the previous command).
        mutating func nextCommand() -> Character? {
            skipSeparators()
            guard index < chars.count, "MmLlHhVvCcAaZz".contains(chars[index]) else { return nil }
            defer { index += 1 }
            return chars[index]
        }

        mutating func nextNumber() -> CGFloat {
            skipSeparators()
            var s = ""
            if index < chars.count, chars[index] == "+" || chars[index] == "-" {
                s.append(chars[index])
                index += 1
            }
            var sawDot = false
            while index < chars.count {
                let c = chars[index]
                if c.isNumber {
                    s.append(c)
                    index += 1
                } else if c == "." && !sawDot {
                    sawDot = true
                    s.append(c)
                    index += 1
                } else {
                    break
                }
            }
            return CGFloat(Double(s) ?? 0)
        }
    }

    /// Parses `d` into an `NSBezierPath`, applying `transform` to every
    /// move/line endpoint and every bezier control point — including those
    /// generated from arc commands — before adding it to the path. Doing
    /// the coordinate mapping per-point (rather than on the finished path)
    /// keeps arc-derived curves correct even when `transform` includes a
    /// reflection (e.g. flipping SVG's y-down axis to AppKit's y-up).
    ///
    /// Supports M/m, L/l, H/h, V/v, C/c, A/a, Z/z — the commands used by the
    /// Octicon "copilot" glyph.
    static func path(from d: String, transform: (CGPoint) -> CGPoint) -> NSBezierPath {
        var scanner = PathScanner(d)
        let bezier = NSBezierPath()

        var current = CGPoint.zero
        var subpathStart = CGPoint.zero
        var command: Character?

        while !scanner.isAtEnd {
            if let c = scanner.nextCommand() {
                command = c
            }
            guard let cmd = command else { break }

            switch cmd {
            case "M", "m":
                let dx = scanner.nextNumber(), dy = scanner.nextNumber()
                let p = cmd == "m" ? CGPoint(x: current.x + dx, y: current.y + dy) : CGPoint(x: dx, y: dy)
                bezier.move(to: transform(p))
                current = p
                subpathStart = p
                command = (cmd == "m") ? "l" : "L"

            case "L", "l":
                let dx = scanner.nextNumber(), dy = scanner.nextNumber()
                let p = cmd == "l" ? CGPoint(x: current.x + dx, y: current.y + dy) : CGPoint(x: dx, y: dy)
                bezier.line(to: transform(p))
                current = p

            case "H", "h":
                let dx = scanner.nextNumber()
                let p = cmd == "h" ? CGPoint(x: current.x + dx, y: current.y) : CGPoint(x: dx, y: current.y)
                bezier.line(to: transform(p))
                current = p

            case "V", "v":
                let dy = scanner.nextNumber()
                let p = cmd == "v" ? CGPoint(x: current.x, y: current.y + dy) : CGPoint(x: current.x, y: dy)
                bezier.line(to: transform(p))
                current = p

            case "C", "c":
                let x1 = scanner.nextNumber(), y1 = scanner.nextNumber()
                let x2 = scanner.nextNumber(), y2 = scanner.nextNumber()
                let x = scanner.nextNumber(), y = scanner.nextNumber()
                let cp1 = cmd == "c" ? CGPoint(x: current.x + x1, y: current.y + y1) : CGPoint(x: x1, y: y1)
                let cp2 = cmd == "c" ? CGPoint(x: current.x + x2, y: current.y + y2) : CGPoint(x: x2, y: y2)
                let p = cmd == "c" ? CGPoint(x: current.x + x, y: current.y + y) : CGPoint(x: x, y: y)
                bezier.curve(to: transform(p), controlPoint1: transform(cp1), controlPoint2: transform(cp2))
                current = p

            case "A", "a":
                let rx = scanner.nextNumber(), ry = scanner.nextNumber()
                let rotation = scanner.nextNumber()
                let largeArc = scanner.nextNumber() != 0
                let sweep = scanner.nextNumber() != 0
                let x = scanner.nextNumber(), y = scanner.nextNumber()
                let p = cmd == "a" ? CGPoint(x: current.x + x, y: current.y + y) : CGPoint(x: x, y: y)
                for segment in arcToBezierSegments(from: current, to: p, rx: rx, ry: ry, xAxisRotationDeg: rotation, largeArc: largeArc, sweep: sweep) {
                    bezier.curve(to: transform(segment.end), controlPoint1: transform(segment.cp1), controlPoint2: transform(segment.cp2))
                }
                current = p

            case "Z", "z":
                bezier.close()
                current = subpathStart

            default:
                return bezier
            }
        }

        return bezier
    }

    /// Converts one SVG elliptical-arc command into one or more cubic
    /// bezier segments, per the SVG spec's endpoint-to-center
    /// parameterization (appendix F.6).
    private static func arcToBezierSegments(from p0: CGPoint, to p1: CGPoint, rx: CGFloat, ry: CGFloat, xAxisRotationDeg: CGFloat, largeArc: Bool, sweep: Bool) -> [ArcSegment] {
        guard p0 != p1 else { return [] }

        var rx = abs(rx)
        var ry = abs(ry)
        guard rx > 0, ry > 0 else {
            return [ArcSegment(cp1: p0, cp2: p1, end: p1)]
        }

        let phi = xAxisRotationDeg * .pi / 180
        let cosPhi = cos(phi), sinPhi = sin(phi)

        let dx2 = (p0.x - p1.x) / 2
        let dy2 = (p0.y - p1.y) / 2
        let x1p = cosPhi * dx2 + sinPhi * dy2
        let y1p = -sinPhi * dx2 + cosPhi * dy2

        let lambda = (x1p * x1p) / (rx * rx) + (y1p * y1p) / (ry * ry)
        if lambda > 1 {
            let s = sqrt(lambda)
            rx *= s
            ry *= s
        }

        let rxSq = rx * rx, rySq = ry * ry
        let x1pSq = x1p * x1p, y1pSq = y1p * y1p
        let num = max(0, rxSq * rySq - rxSq * y1pSq - rySq * x1pSq)
        let den = rxSq * y1pSq + rySq * x1pSq
        var coef = den == 0 ? 0 : sqrt(num / den)
        if largeArc == sweep { coef = -coef }
        let cxp = coef * (rx * y1p / ry)
        let cyp = coef * (-ry * x1p / rx)

        let cx = cosPhi * cxp - sinPhi * cyp + (p0.x + p1.x) / 2
        let cy = sinPhi * cxp + cosPhi * cyp + (p0.y + p1.y) / 2

        func vectorAngle(_ ux: CGFloat, _ uy: CGFloat, _ vx: CGFloat, _ vy: CGFloat) -> CGFloat {
            let dot = ux * vx + uy * vy
            let len = sqrt((ux * ux + uy * uy) * (vx * vx + vy * vy))
            var angle = acos(max(-1, min(1, dot / len)))
            if ux * vy - uy * vx < 0 { angle = -angle }
            return angle
        }

        let theta1 = vectorAngle(1, 0, (x1p - cxp) / rx, (y1p - cyp) / ry)
        var dtheta = vectorAngle((x1p - cxp) / rx, (y1p - cyp) / ry, (-x1p - cxp) / rx, (-y1p - cyp) / ry)
        if !sweep, dtheta > 0 { dtheta -= 2 * .pi }
        if sweep, dtheta < 0 { dtheta += 2 * .pi }

        let segmentCount = max(1, Int(ceil(abs(dtheta) / (.pi / 2))))
        let delta = dtheta / CGFloat(segmentCount)

        var segments: [ArcSegment] = []
        var angleStart = theta1
        for _ in 0..<segmentCount {
            let angleEnd = angleStart + delta
            let t = 4.0 / 3.0 * tan(delta / 4)

            let cosStart = cos(angleStart), sinStart = sin(angleStart)
            let cosEnd = cos(angleEnd), sinEnd = sin(angleEnd)

            let u1 = CGPoint(x: cosStart - t * sinStart, y: sinStart + t * cosStart)
            let u2 = CGPoint(x: cosEnd + t * sinEnd, y: sinEnd - t * cosEnd)
            let u3 = CGPoint(x: cosEnd, y: sinEnd)

            func toEllipse(_ p: CGPoint) -> CGPoint {
                let ex = p.x * rx, ey = p.y * ry
                return CGPoint(x: cosPhi * ex - sinPhi * ey + cx, y: sinPhi * ex + cosPhi * ey + cy)
            }

            segments.append(ArcSegment(cp1: toEllipse(u1), cp2: toEllipse(u2), end: toEllipse(u3)))
            angleStart = angleEnd
        }

        return segments
    }
}
