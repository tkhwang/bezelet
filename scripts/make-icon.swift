// Draws the app icon and writes Resources/AppIcon.icns.
// Run after changing the artwork: swift scripts/make-icon.swift
import AppKit

func color(_ hex: Int) -> CGColor {
    CGColor(srgbRed: CGFloat(hex >> 16 & 255) / 255, green: CGFloat(hex >> 8 & 255) / 255,
            blue: CGFloat(hex & 255) / 255, alpha: 1)
}
let navy = color(0x13244B), cream = color(0xF4EAD5), ochre = color(0xC8963E)

/// Artwork coordinates: a 1254-point square with the origin at the top left.
func drawArtwork(in context: CGContext, showsFolder: Bool) {
    func fill(_ path: CGPath, _ color: CGColor) {
        context.addPath(path)
        context.setFillColor(color)
        context.fillPath()
    }
    func oval(_ x: CGFloat, _ y: CGFloat, _ rx: CGFloat, _ ry: CGFloat) -> CGPath {
        CGPath(ellipseIn: CGRect(x: x - rx, y: y - ry, width: rx * 2, height: ry * 2), transform: nil)
    }

    context.setFillColor(navy)
    context.fill(CGRect(x: 0, y: 0, width: 1254, height: 1254))

    // The label runs under the body, so only its left corners show as rounded.
    fill(CGPath(roundedRect: CGRect(x: 85, y: 651, width: 340, height: 260),
                cornerWidth: 50, cornerHeight: 50, transform: nil), ochre)
    if showsFolder {
        let folder = CGMutablePath()
        folder.addRoundedRect(in: CGRect(x: 137, y: 723, width: 197, height: 130), cornerWidth: 22, cornerHeight: 22)
        fill(folder, cream)
        let tab = CGMutablePath()
        tab.move(to: CGPoint(x: 137, y: 780))
        tab.addArc(tangent1End: CGPoint(x: 137, y: 697), tangent2End: CGPoint(x: 220, y: 697), radius: 22)
        tab.addArc(tangent1End: CGPoint(x: 226, y: 697), tangent2End: CGPoint(x: 244, y: 723), radius: 18)
        tab.addLine(to: CGPoint(x: 244, y: 723))
        tab.addLine(to: CGPoint(x: 244, y: 780))
        tab.closeSubpath()
        fill(tab, cream)
    }

    // Body: a dome, straight sides and three scallops with arches between them.
    let body = CGMutablePath()
    func quarter(from start: CGPoint, to end: CGPoint, verticalFirst: Bool) {
        let k: CGFloat = 0.5523, dx = end.x - start.x, dy = end.y - start.y
        body.addCurve(to: end,
                      control1: verticalFirst ? CGPoint(x: start.x, y: start.y + dy * k) : CGPoint(x: start.x + dx * k, y: start.y),
                      control2: verticalFirst ? CGPoint(x: end.x - dx * k, y: end.y) : CGPoint(x: end.x, y: end.y - dy * k))
    }
    let left: CGFloat = 367, right: CGFloat = 1257, middle: CGFloat = 812, hem: CGFloat = 1060
    body.move(to: CGPoint(x: left, y: 556))
    quarter(from: CGPoint(x: left, y: 556), to: CGPoint(x: middle, y: 112), verticalFirst: true)
    quarter(from: CGPoint(x: middle, y: 112), to: CGPoint(x: right, y: 556), verticalFirst: false)
    body.addLine(to: CGPoint(x: right, y: hem))
    // From right to left: x where each half curve ends, and its depth.
    var pen = CGPoint(x: right, y: hem)
    for (x, y) in [(1147, 1171), (1038, hem), (980, 992), (922, hem), (814, 1171), (706, hem),
                   (648, 992), (590, hem), (479, 1171), (left, hem)] as [(CGFloat, CGFloat)] {
        let next = CGPoint(x: x, y: y)
        quarter(from: pen, to: next, verticalFirst: pen.y == hem)
        pen = next
    }
    body.closeSubpath()
    fill(body, cream)

    context.saveGState()
    context.addPath(body)
    context.clip()
    let band = CGMutablePath()
    band.move(to: CGPoint(x: left, y: 915))
    band.addQuadCurve(to: CGPoint(x: right, y: 915), control: CGPoint(x: middle, y: 839))
    band.addLine(to: CGPoint(x: right, y: 1254))
    band.addLine(to: CGPoint(x: left, y: 1254))
    band.closeSubpath()
    fill(band, ochre)
    context.restoreGState()

    fill(oval(669, 530, 51, 88), ochre)
    fill(oval(945, 530, 51, 88), ochre)
    fill(oval(807, 696, 48, 64), ochre)
}

/// macOS icon grid: an 824-point rounded tile centered on a 1024-point canvas.
func png(pixels: Int) -> Data {
    let context = CGContext(data: nil, width: pixels, height: pixels, bitsPerComponent: 8, bytesPerRow: 0,
                            space: CGColorSpace(name: CGColorSpace.sRGB)!,
                            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    let scale = CGFloat(pixels) / 1024
    context.scaleBy(x: scale, y: scale)
    context.addPath(CGPath(roundedRect: CGRect(x: 100, y: 100, width: 824, height: 824),
                           cornerWidth: 185, cornerHeight: 185, transform: nil))
    context.clip()
    context.translateBy(x: 100, y: 924)
    context.scaleBy(x: 824.0 / 1254, y: -824.0 / 1254)
    // Up to 32 pixels the folder reads as a hole in the label, so those sizes leave it out.
    drawArtwork(in: context, showsFolder: pixels > 32)
    return NSBitmapImageRep(cgImage: context.makeImage()!).representation(using: .png, properties: [:])!
}

let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
let work = FileManager.default.temporaryDirectory.appendingPathComponent("Bezelet-\(UUID().uuidString)")
let iconset = work.appendingPathComponent("AppIcon.iconset")
try FileManager.default.createDirectory(at: iconset, withIntermediateDirectories: true)
defer { try? FileManager.default.removeItem(at: work) }
for size in [16, 32, 128, 256, 512] {
    try png(pixels: size).write(to: iconset.appendingPathComponent("icon_\(size)x\(size).png"))
    try png(pixels: size * 2).write(to: iconset.appendingPathComponent("icon_\(size)x\(size)@2x.png"))
}
let iconutil = Process()
iconutil.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
iconutil.arguments = ["-c", "icns", iconset.path, "-o", root.appendingPathComponent("Resources/AppIcon.icns").path]
try iconutil.run()
iconutil.waitUntilExit()
guard iconutil.terminationStatus == 0 else { fatalError("iconutil failed") }
