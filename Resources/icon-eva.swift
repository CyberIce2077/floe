// Draws Floe's app icon for the Eva theme and writes Resources/Eva.icns.
// Run from the repo root: swift Resources/icon.swift
import AppKit

// The palette in docs/DESIGN.md.
func color(_ hex: UInt32) -> CGColor {
    CGColor(srgbRed: CGFloat(hex >> 16 & 0xFF) / 255, green: CGFloat(hex >> 8 & 0xFF) / 255, blue: CGFloat(hex & 0xFF) / 255, alpha: 1)
}
let orange = color(0xFF9A1F), ember = color(0xB0702A), panel = color(0x0B0907)

typealias Points = [(CGFloat, CGFloat)]

func polygon(_ ctx: CGContext, _ pts: Points) {
    ctx.beginPath()
    ctx.move(to: CGPoint(x: pts[0].0, y: pts[0].1))
    for p in pts.dropFirst() { ctx.addLine(to: CGPoint(x: p.0, y: p.1)) }
    ctx.closePath()
}

func fill(_ ctx: CGContext, _ pts: Points, _ c: CGColor) {
    polygon(ctx, pts)
    ctx.setFillColor(c)
    ctx.fillPath()
}

func stroke(_ ctx: CGContext, _ pts: Points, _ c: CGColor, _ width: CGFloat) {
    polygon(ctx, pts)
    ctx.setStrokeColor(c)
    ctx.setLineWidth(width)
    ctx.strokePath()
}

// Canvas follows Apple's macOS grid: 1024 points, an 824-point rounded square. That shape is macOS's, the rest is flat and angular.
func draw(_ ctx: CGContext) {
    let shape = CGPath(roundedRect: CGRect(x: 100, y: 100, width: 824, height: 824), cornerWidth: 185, cornerHeight: 185, transform: nil)
    ctx.saveGState()
    ctx.addPath(shape)
    ctx.clip()
    ctx.setFillColor(color(0x000000))
    ctx.fill(CGRect(x: 0, y: 0, width: 1024, height: 1024))
    ctx.setLineJoin(.miter)

    // The same floe as the menu bar icon. Below the water: larger than what shows above, and only an outline.
    let below: Points = [(260, 440), (757, 440), (804, 335), (716, 213), (519, 172), (315, 200), (220, 322)]
    fill(ctx, below, color(0x2A1B0B))
    fill(ctx, [(548, 440), (757, 440), (804, 335), (716, 213), (519, 172), (580, 310)], panel)
    stroke(ctx, below, ember, 18)

    // Above it: faceted ice, pale because orange would read as a warm state.
    fill(ctx, [(315, 504), (383, 626), (471, 749), (573, 776), (662, 654), (702, 504)], color(0xF4F1EC))
    fill(ctx, [(315, 504), (383, 626), (471, 749), (452, 610), (404, 504)], color(0xC9C4BB))
    fill(ctx, [(560, 504), (588, 640), (573, 776), (662, 654), (702, 504)], color(0x9A958C))

    // The waterline, in the slanted segments of the app's meters.
    for x in stride(from: CGFloat(70), to: 960, by: 74) {
        fill(ctx, [(x, 457), (x + 50, 457), (x + 66, 487), (x + 16, 487)], orange)
    }

    // A four-point glint, the one Stay awake puts in the menu bar.
    let (cx, cy, r): (CGFloat, CGFloat, CGFloat) = (778, 758, 70), d = r * 0.2
    fill(ctx, [(cx, cy + r), (cx + d, cy + d), (cx + r, cy), (cx + d, cy - d), (cx, cy - r), (cx - d, cy - d), (cx - r, cy), (cx - d, cy + d)], orange)

    // The border; the clip keeps its inner half.
    ctx.addPath(shape)
    ctx.setStrokeColor(orange)
    ctx.setLineWidth(28)
    ctx.strokePath()
    ctx.restoreGState()
}

func render(_ px: Int) -> Data {
    let ctx = CGContext(data: nil, width: px, height: px, bitsPerComponent: 8, bytesPerRow: 0,
                        space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    ctx.scaleBy(x: CGFloat(px) / 1024, y: CGFloat(px) / 1024)
    ctx.interpolationQuality = .high
    draw(ctx)
    return NSBitmapImageRep(cgImage: ctx.makeImage()!).representation(using: .png, properties: [:])!
}

let set = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("Eva.iconset")
try? FileManager.default.removeItem(at: set)
try! FileManager.default.createDirectory(at: set, withIntermediateDirectories: true)
for pt in [16, 32, 128, 256, 512] {
    try! render(pt).write(to: set.appendingPathComponent("icon_\(pt)x\(pt).png"))
    try! render(pt * 2).write(to: set.appendingPathComponent("icon_\(pt)x\(pt)@2x.png"))
}
let p = Process()
p.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
p.arguments = ["-c", "icns", set.path, "-o", "Resources/Eva.icns"]
try! p.run()
p.waitUntilExit()
try! render(1024).write(to: URL(fileURLWithPath: CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "/dev/null"))
