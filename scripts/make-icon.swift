// Run from the project root with swift scripts/make-icon.swift.
// All artwork uses a 1024-unit, top-left-origin grid in sRGB.
import CoreGraphics
import Foundation
import ImageIO

let rgb = CGColorSpace(name: CGColorSpace.sRGB)!
let white = 0xffffff

func color(_ hex: Int, _ alpha: CGFloat = 1) -> CGColor {
    let channels = [16, 8, 0].map { CGFloat((hex >> $0) & 255) / 255 }
    return CGColor(colorSpace: rgb, components: channels + [alpha])!
}

// One continuous corner, repeated about the center. The curve eases into
// the straight sides with zero curvature at each end.
func tile() -> CGPath {
    let half: CGFloat = 412
    let radius: CGFloat = 185
    let p = CGMutablePath()
    for i in 0..<4 {
        let t = CGAffineTransform(translationX: 512, y: 512).rotated(by: .pi * CGFloat(i) / 2)
        func point(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
            CGPoint(x: half - radius * x, y: -half + radius * y).applying(t)
        }
        let start = point(1.5287, 0)
        if i == 0 { p.move(to: start) } else { p.addLine(to: start) }
        p.addCurve(to: point(0.6699, 0.0652), control1: point(1.0885, 0), control2: point(0.8684, 0))
        p.addCurve(to: point(0.0652, 0.6699), control1: point(0.3836, 0.1593), control2: point(0.1593, 0.3836))
        p.addCurve(to: point(0, 1.5287), control1: point(0, 0.8684), control2: point(0, 1.0885))
    }
    p.closeSubpath()
    return p
}

func rounded(_ bounds: CGRect, _ radius: CGFloat) -> CGPath {
    CGPath(roundedRect: bounds, cornerWidth: radius, cornerHeight: radius, transform: nil)
}

struct Artwork {
    let g: CGContext
    let pixels: Int

    func clipped(_ path: CGPath, _ draw: () -> Void) {
        g.saveGState()
        g.addPath(path)
        g.clip()
        draw()
        g.restoreGState()
    }

    func fill(_ path: CGPath, _ paint: CGColor) {
        g.addPath(path)
        g.setFillColor(paint)
        g.fillPath()
    }

    func linear(_ colors: [CGColor], from a: CGPoint, to b: CGPoint) {
        let ramp = CGGradient(colorsSpace: rgb, colors: colors as CFArray, locations: nil)!
        g.drawLinearGradient(ramp, start: a, end: b, options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
    }

    func glow(_ x: CGFloat, _ y: CGFloat, _ radius: CGFloat, _ hue: Int, _ opacity: CGFloat) {
        let center = CGPoint(x: x, y: y)
        let colors = [color(hue, opacity), color(hue, opacity * 0.5), color(hue, 0)]
        let ramp = CGGradient(colorsSpace: rgb, colors: colors as CFArray, locations: nil)!
        g.drawRadialGradient(ramp, startCenter: center, startRadius: 0, endCenter: center, endRadius: radius, options: [])
    }

    // CGContext shadow measurements are in device space, even after scaling.
    func shadow(_ path: CGPath, dy: CGFloat, blur: CGFloat, paint: CGColor) {
        let scale = hypot(g.ctm.a, g.ctm.b)
        g.saveGState()
        g.setShadow(offset: CGSize(width: 0, height: -dy * scale), blur: blur * scale, color: paint)
        fill(path, color(0x152875))
        g.restoreGState()
    }

    func rim(_ path: CGPath, _ width: CGFloat, _ colors: [CGColor]) {
        let box = path.boundingBoxOfPath
        clipped(path.copy(strokingWithWidth: width, lineCap: .round, lineJoin: .round, miterLimit: 1)) {
            linear(colors, from: CGPoint(x: box.minX, y: box.minY), to: CGPoint(x: box.maxX, y: box.maxY))
        }
    }

    func base() {
        let body = tile()
        shadow(body, dy: 15, blur: 26, paint: color(0x11133c, 0.24))
        shadow(body, dy: 3, blur: 6, paint: color(0x070d33, 0.16))
        clipped(body) {
            linear([color(0x409aff), color(0x235df7), color(0x3022c4)],
                   from: CGPoint(x: 445, y: 100), to: CGPoint(x: 610, y: 924))
            glow(195, 142, 620, 0x52e7ff, 0.73)
            glow(867, 857, 600, 0x811fff, 0.5)
            glow(144, 800, 470, 0x0058e1, 0.65)
            rim(body, 30, [color(white, 0.09), color(white, 0), color(0x11026d, 0.16)])
            rim(body, 8, [color(white, 0.55), color(white, 0.08), color(0x140082, 0.28)])
        }
    }

    let tilt = CGAffineTransform(translationX: 432, y: 451).rotated(by: -12 * .pi / 180)
    let back = CGRect(x: -223, y: -182, width: 446, height: 364)

    // Project a softly diffused silhouette of the mint pane into the glass.
    // Only the shadow lands within the clip, the source is off the canvas.
    func transmittedLight() {
        let scale = g.ctm.a
        var source = CGAffineTransform(translationX: -2048, y: 0)
        var orientation = tilt
        let pane = rounded(back, 62).copy(using: &orientation)!.copy(using: &source)!
        g.saveGState()
        g.setShadow(offset: CGSize(width: 2048 * scale, height: 0), blur: 38 * scale,
                    color: color(0x57f7ea, 0.42))
        fill(pane, color(white))
        g.restoreGState()
    }

    func pane(_ rect: CGRect, rear: Bool) {
        let small = pixels <= 32
        let radius: CGFloat = small ? 54 : 62
        let path = rounded(rect, radius)
        let top = CGPoint(x: rect.midX, y: rect.minY)
        let bottom = CGPoint(x: rect.midX, y: rect.maxY)
        shadow(path, dy: 25, blur: 48, paint: color(0x04115e, rear ? 0.32 : 0.45))
        shadow(path, dy: 6, blur: 12, paint: color(0x061062, 0.26))
        clipped(path) {
            let colors = rear ? [0x89fff0, 0x21e5d5, 0x08b4cf] : [0xffffff, 0xe7efff, 0xa4c0ff]
            linear(colors.map { color($0) }, from: top, to: bottom)
            if !rear {
                if !small { transmittedLight() }
                glow(rect.minX, rect.minY + 120, 290, 0xffffff, 0.42)
                glow(rect.maxX, rect.maxY, 290, 0xc3a8ff, 0.67)
            }
            titleBar(rect, rear: rear)
            rim(path, 15, [color(white, 0.33), color(white, 0.06), color(0x423bb5, 0.15)])
            rim(path, 6, [color(white, 0.93), color(white, 0.32), color(white, 0.68)])
        }
    }

    func titleBar(_ rect: CGRect, rear: Bool) {
        // At list sizes center the controls on pixel centers and give each
        // its own pixel of whitespace. Omit the far controls at 16 px.
        let height, diameter, spacing, start: CGFloat
        switch pixels {
        case 16: (height, diameter, spacing, start) = (128, 68, 128, 96)
        case 32: (height, diameter, spacing, start) = (96, 42, 64, 48)
        default: (height, diameter, spacing, start) = (87, 26, 44, 54)
        }
        let bar = CGRect(x: rect.minX, y: rect.minY, width: rect.width, height: height)
        g.setFillColor(color(white, rear ? 0.23 : 0.82))
        g.fill(bar)
        g.setFillColor(color(rear ? 0x036e9a : 0x426599, 0.22))
        g.fill(CGRect(x: bar.minX, y: bar.maxY, width: bar.width, height: pixels <= 32 ? 12 : 2))
        if pixels == 16 && rear { return }
        let ink = color(rear ? 0x02849f : (pixels <= 32 ? 0x0033b5 : 0x3864e8))
        for i in 0..<3 {
            let x = rect.minX + start + CGFloat(i) * spacing
            let dot = CGRect(x: x - diameter/2, y: bar.midY - diameter/2, width: diameter, height: diameter)
            fill(CGPath(ellipseIn: dot, transform: nil), ink)
        }
    }

    func draw() {
        base()
        g.saveGState()
        g.concatenate(tilt)
        pane(back, rear: true)
        g.restoreGState()
        switch pixels {
        case 16: pane(CGRect(x: 384, y: 416, width: 448, height: 384), rear: false)
        case 32: pane(CGRect(x: 352, y: 384, width: 480, height: 384), rear: false)
        default: pane(CGRect(x: 351, y: 379, width: 476, height: 385), rear: false)
        }
    }
}

func render(_ pixels: Int) -> Data {
    // Supersample the curves and shadows, especially for Finder list sizes.
    let side = max(512, pixels * 2)
    func canvas(_ dimension: Int) -> CGContext {
        CGContext(data: nil, width: dimension, height: dimension, bitsPerComponent: 8,
                  bytesPerRow: 0, space: rgb, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    }
    let g = canvas(side)
    g.translateBy(x: 0, y: CGFloat(side))
    g.scaleBy(x: CGFloat(side)/1024, y: -CGFloat(side)/1024)
    Artwork(g: g, pixels: pixels).draw()
    let output = canvas(pixels)
    output.interpolationQuality = .high
    output.draw(g.makeImage()!, in: CGRect(x: 0, y: 0, width: pixels, height: pixels))
    let data = NSMutableData()
    let writer = CGImageDestinationCreateWithData(data, "public.png" as CFString, 1, nil)!
    CGImageDestinationAddImage(writer, output.makeImage()!, nil)
    precondition(CGImageDestinationFinalize(writer), "PNG encoding failed")
    return data as Data
}

let files = FileManager.default
let iconset = files.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".iconset")
let previews = URL(fileURLWithPath: "Resources/icon/preview", isDirectory: true)
try files.createDirectory(at: iconset, withIntermediateDirectories: true)
defer { try? files.removeItem(at: iconset) }
try files.createDirectory(at: previews, withIntermediateDirectories: true)
var images = [Int: Data]()
for points in [16, 32, 128, 256, 512] {
    for scale in 1...2 {
        let pixels = points * scale
        if images[pixels] == nil { images[pixels] = render(pixels) }
        let suffix = scale == 1 ? "" : "@2x"
        let name = "icon_\(points)x\(points)\(suffix).png"
        try images[pixels]!.write(to: iconset.appendingPathComponent(name))
    }
}
for pixels in [16, 32, 128, 1024] {
    try images[pixels]!.write(to: previews.appendingPathComponent("icon-\(pixels).png"))
}
let iconutil = Process()
iconutil.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
iconutil.arguments = ["-c", "icns", iconset.path, "-o", "Resources/AppIcon.icns"]
try iconutil.run()
iconutil.waitUntilExit()
if iconutil.terminationStatus != 0 { throw CocoaError(.fileWriteUnknown) }
