import AppKit
import CoreGraphics
import Foundation
import UniformTypeIdentifiers

// Renders the CopilotGauge app icon at 1024x1024 in a macOS 26 (Tahoe)
// "Liquid Glass"-style treatment: a continuous rounded-rect tile with a dark
// glass gradient, a baked-in top specular highlight, a gradient gauge ring
// with a soft glow, and the GitHub Octicon "copilot" glyph in white — the
// same ring + glyph as the menu bar icon, but with the glyph sized smaller
// relative to the ring at this larger scale.
//
// Because we only have Command Line Tools (no Xcode / Icon Composer), the
// Liquid Glass effects (highlights, shadows) are baked into a static raster
// rather than left to the system to apply from a `.icon` layer file. The
// output is a plain PNG, from which `iconutil` builds a legacy `.icns`.
//
// Usage: swiftc tools/RenderIcon.swift Sources/CopilotGauge/SVGPath.swift \
//          -o /tmp/rendericon && /tmp/rendericon <output.png>

// GitHub Octicon "copilot" (16x16 viewBox), two subpaths — identical to the
// glyph drawn in GaugeIcon.swift.
let glyphPath1 = "M7.998 15.035c-4.562 0-7.873-2.914-7.998-3.749V9.338c.085-.628.677-1.686 1.588-2.065.013-.07.024-.143.036-.218.029-.183.06-.384.126-.612-.201-.508-.254-1.084-.254-1.656 0-.87.128-1.769.693-2.484.579-.733 1.494-1.124 2.724-1.261 1.206-.134 2.262.034 2.944.765.05.053.096.108.139.165.044-.057.094-.112.143-.165.682-.731 1.738-.899 2.944-.765 1.23.137 2.145.528 2.724 1.261.566.715.693 1.614.693 2.484 0 .572-.053 1.148-.254 1.656.066.228.098.429.126.612.012.076.024.148.037.218.924.385 1.522 1.471 1.591 2.095v1.872c0 .766-3.351 3.795-8.002 3.795Zm0-1.485c2.28 0 4.584-1.11 5.002-1.433V7.862l-.023-.116c-.49.21-1.075.291-1.727.291-1.146 0-2.059-.327-2.71-.991A3.222 3.222 0 0 1 8 6.303a3.24 3.24 0 0 1-.544.743c-.65.664-1.563.991-2.71.991-.652 0-1.236-.081-1.727-.291l-.023.116v4.255c.419.323 2.722 1.433 5.002 1.433ZM6.762 2.83c-.193-.206-.637-.413-1.682-.297-1.019.113-1.479.404-1.713.7-.247.312-.369.789-.369 1.554 0 .793.129 1.171.308 1.371.162.181.519.379 1.442.379.853 0 1.339-.235 1.638-.54.315-.322.527-.827.617-1.553.117-.935-.037-1.395-.241-1.614Zm4.155-.297c-1.044-.116-1.488.091-1.681.297-.204.219-.359.679-.242 1.614.091.726.303 1.231.618 1.553.299.305.784.54 1.638.54.922 0 1.28-.198 1.442-.379.179-.2.308-.578.308-1.371 0-.765-.123-1.242-.37-1.554-.233-.296-.693-.587-1.713-.7Z"
let glyphPath2 = "M6.25 9.037a.75.75 0 0 1 .75.75v1.501a.75.75 0 0 1-1.5 0V9.787a.75.75 0 0 1 .75-.75Zm4.25.75v1.501a.75.75 0 0 1-1.5 0V9.787a.75.75 0 0 1 1.5 0Z"

let size: CGFloat = 1024
let glyphViewBox: CGFloat = 16

func srgb(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat, _ a: CGFloat = 1) -> CGColor {
    CGColor(srgbRed: r / 255, green: g / 255, blue: b / 255, alpha: a)
}

@main
enum RenderIcon {
    static func main() {
        let space = CGColorSpace(name: CGColorSpace.sRGB)!
        guard let ctx = CGContext(
            data: nil,
            width: Int(size),
            height: Int(size),
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: space,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { fatalError("could not create context") }

        ctx.interpolationQuality = .high
        ctx.setAllowsAntialiasing(true)

// MARK: - Tile geometry (continuous-curvature rounded rect, full-bleed with
// a small margin to leave room for a soft contact shadow).
let margin: CGFloat = 44
let tile = CGRect(x: margin, y: margin, width: size - 2 * margin, height: size - 2 * margin)
let cornerRadius = tile.width * 0.2237  // Apple icon-grid corner ratio
let tilePath = CGPath(roundedRect: tile, cornerWidth: cornerRadius, cornerHeight: cornerRadius, transform: nil)

// Soft contact shadow under the tile (so the white tile reads as a distinct
// surface on any backdrop).
ctx.saveGState()
ctx.setShadow(offset: CGSize(width: 0, height: -9), blur: 34, color: srgb(0, 0, 0, 0.28))
ctx.addPath(tilePath)
ctx.setFillColor(srgb(245, 247, 250))
ctx.fillPath()
ctx.restoreGState()

// MARK: - Tile background: subtle near-white vertical gradient (top brighter,
// bottom faintly cooler) so the white glass has dimension instead of a flat
// fill.
ctx.saveGState()
ctx.addPath(tilePath)
ctx.clip()

let bgGradient = CGGradient(colorsSpace: space, colors: [
    srgb(255, 255, 255),   // top — pure white
    srgb(247, 249, 252),
    srgb(233, 237, 242),   // bottom — faint cool grey
] as CFArray, locations: [0, 0.6, 1])!
ctx.drawLinearGradient(bgGradient,
                       start: CGPoint(x: tile.midX, y: tile.maxY),
                       end: CGPoint(x: tile.midX, y: tile.minY),
                       options: [])

// Soft inner shading along the bottom for a grounded glass feel.
let innerShade = CGGradient(colorsSpace: space, colors: [
    srgb(180, 190, 205, 0),
    srgb(180, 190, 205, 0.35),
] as CFArray, locations: [0, 1])!
ctx.drawLinearGradient(innerShade,
                       start: CGPoint(x: tile.midX, y: tile.minY + tile.height * 0.32),
                       end: CGPoint(x: tile.midX, y: tile.minY),
                       options: [])

// Crisp specular sheen along the very top edge.
let sheen = CGGradient(colorsSpace: space, colors: [
    srgb(255, 255, 255, 0.9),
    srgb(255, 255, 255, 0),
] as CFArray, locations: [0, 1])!
ctx.drawLinearGradient(sheen,
                       start: CGPoint(x: tile.midX, y: tile.maxY),
                       end: CGPoint(x: tile.midX, y: tile.maxY - tile.height * 0.18),
                       options: [])
ctx.restoreGState()

// MARK: - Rim lights on the tile edge (bright top, soft grey bottom) for depth.
ctx.saveGState()
ctx.addPath(tilePath)
ctx.setLineWidth(3)
ctx.replacePathWithStrokedPath()
ctx.clip()
let rim = CGGradient(colorsSpace: space, colors: [
    srgb(255, 255, 255, 0.95),
    srgb(255, 255, 255, 0.1),
    srgb(150, 160, 175, 0.45),
] as CFArray, locations: [0, 0.5, 1])!
ctx.drawLinearGradient(rim,
                       start: CGPoint(x: tile.midX, y: tile.maxY),
                       end: CGPoint(x: tile.midX, y: tile.minY),
                       options: [])
ctx.restoreGState()

// MARK: - Gauge ring: a 75%-filled arc that sweeps clockwise from the top,
// exactly like the menu bar gauge (start at 12 o'clock, fill clockwise), so
// the icon reads as a quota diagram rather than a plain circle. Green to
// signal a healthy quota.
let center = CGPoint(x: tile.midX, y: tile.midY)
let ringDiameter = tile.width * 0.621   // ~3-4% larger than before (was 0.60)
let ringRadius = ringDiameter / 2
let ringWidth = tile.width * 0.054
let ringRect = CGRect(x: center.x - ringRadius, y: center.y - ringRadius, width: ringDiameter, height: ringDiameter)

let fraction: CGFloat = 0.75
let startAngle = CGFloat.pi / 2                  // top (12 o'clock)
let endAngle = startAngle - 2 * .pi * fraction   // clockwise sweep of 270°

func arcPath() -> CGPath {
    let p = CGMutablePath()
    p.addArc(center: center, radius: ringRadius, startAngle: startAngle, endAngle: endAngle, clockwise: true)
    return p
}

// Faint full-circle track — the unfilled remainder of the gauge (a soft grey
// so it reads on the white background).
ctx.saveGState()
ctx.addPath(CGPath(ellipseIn: ringRect, transform: nil))
ctx.setLineWidth(ringWidth)
ctx.setStrokeColor(srgb(0, 0, 0, 0.08))
ctx.strokePath()
ctx.restoreGState()

// Soft green glow under the active arc (gentle on white — a halo, not a smear).
ctx.saveGState()
ctx.setShadow(offset: .zero, blur: 26, color: srgb(40, 190, 105, 0.35))
ctx.addPath(arcPath())
ctx.setLineWidth(ringWidth)
ctx.setLineCap(.round)
ctx.setStrokeColor(srgb(40, 190, 105, 0.8))
ctx.strokePath()
ctx.restoreGState()

// Green gradient fill of the active arc, clipped to its stroked outline.
// Wide tonal range: bright mint -> deep green for a richer, more dimensional ring.
ctx.saveGState()
ctx.addPath(arcPath())
ctx.setLineWidth(ringWidth)
ctx.setLineCap(.round)
ctx.replacePathWithStrokedPath()
ctx.clip()
let ringGradient = CGGradient(colorsSpace: space, colors: [
    srgb(170, 240, 175),   // bright mint (top-left)
    srgb(56, 200, 120),    // mid green
    srgb(10, 140, 74),     // deep green (bottom-right)
] as CFArray, locations: [0, 0.5, 1])!
ctx.drawLinearGradient(ringGradient,
                       start: CGPoint(x: ringRect.minX, y: ringRect.maxY),
                       end: CGPoint(x: ringRect.maxX, y: ringRect.minY),
                       options: [])
ctx.restoreGState()

// MARK: - Copilot glyph, centered, ~0.49 of the ring diameter, rendered as a
// piece of glossy black "glass" in the macOS 26 / Liquid Glass idiom:
//   1. a soft drop shadow that lifts the mark off the white surface,
//   2. a graphite -> near-black vertical gradient fill (convex glass body),
//   3. a top specular sheen for the light-from-above highlight,
//   4. a faint bright rim along the very top edge.
// All clipped to the glyph silhouette (both subpaths, nonzero winding — the
// internal cutouts are preserved exactly as in GaugeIcon).
let glyphSide = ringDiameter * 0.49
let glyphBox = CGRect(x: center.x - glyphSide / 2, y: center.y - glyphSide / 2, width: glyphSide, height: glyphSide)
let glyphScale = glyphSide / glyphViewBox

func glyphTransform(_ p: CGPoint) -> CGPoint {
    // SVG is y-down; map into the y-up box (same flip as GaugeIcon).
    CGPoint(x: glyphBox.minX + p.x * glyphScale,
            y: glyphBox.minY + (glyphViewBox - p.y) * glyphScale)
}

let glyphCGPaths = [glyphPath1, glyphPath2].map { SVGPath.path(from: $0, transform: glyphTransform).cgPath }

// 1) Drop shadow + solid dark base (the shadow is cast by this fill; the body
//    is repainted with the gradient next).
ctx.saveGState()
ctx.setShadow(offset: CGSize(width: 0, height: -glyphSide * 0.028), blur: glyphSide * 0.07, color: srgb(0, 0, 0, 0.30))
ctx.setFillColor(srgb(18, 18, 22))
for p in glyphCGPaths { ctx.beginPath(); ctx.addPath(p); ctx.fillPath() }
ctx.restoreGState()

// 2-4) Glass body: gradient fill + specular sheen + top rim, clipped to the glyph.
ctx.saveGState()
for p in glyphCGPaths { ctx.addPath(p) }
ctx.clip()  // nonzero winding — preserves the glyph's internal cutouts

let glyphGradient = CGGradient(colorsSpace: space, colors: [
    srgb(64, 66, 74),    // graphite (top)
    srgb(30, 31, 36),    // mid
    srgb(9, 9, 12),      // near-black (bottom)
] as CFArray, locations: [0, 0.5, 1])!
ctx.drawLinearGradient(glyphGradient,
                       start: CGPoint(x: glyphBox.midX, y: glyphBox.maxY),
                       end: CGPoint(x: glyphBox.midX, y: glyphBox.minY),
                       options: [])

// Specular sheen over the upper portion (light from above).
let glyphSheen = CGGradient(colorsSpace: space, colors: [
    srgb(255, 255, 255, 0.22),
    srgb(255, 255, 255, 0),
] as CFArray, locations: [0, 1])!
ctx.drawLinearGradient(glyphSheen,
                       start: CGPoint(x: glyphBox.midX, y: glyphBox.maxY),
                       end: CGPoint(x: glyphBox.midX, y: glyphBox.midY),
                       options: [])
ctx.restoreGState()

// Faint bright rim along the very top edge of the glyph for a glassy lip.
ctx.saveGState()
for p in glyphCGPaths { ctx.addPath(p) }
ctx.setLineWidth(glyphSide * 0.012)
ctx.replacePathWithStrokedPath()
ctx.clip()
let glyphRim = CGGradient(colorsSpace: space, colors: [
    srgb(255, 255, 255, 0.55),
    srgb(255, 255, 255, 0),
] as CFArray, locations: [0, 1])!
ctx.drawLinearGradient(glyphRim,
                       start: CGPoint(x: glyphBox.midX, y: glyphBox.maxY),
                       end: CGPoint(x: glyphBox.midX, y: glyphBox.maxY - glyphSide * 0.5),
                       options: [])
ctx.restoreGState()

// MARK: - Export PNG.
let outPath = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "AppIcon-1024.png"
guard let image = ctx.makeImage() else { fatalError("could not make image") }
let url = URL(fileURLWithPath: outPath)
guard let dest = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil) else {
    fatalError("could not create destination")
}
CGImageDestinationAddImage(dest, image, nil)
        guard CGImageDestinationFinalize(dest) else { fatalError("could not write PNG") }
        print("Wrote \(outPath) (\(Int(size))x\(Int(size)))")
    }
}
