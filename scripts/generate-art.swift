#!/usr/bin/env swift
// Draws mac'd's art from the Disk Map palette: a treemap with the amber hatch marking space
// you can get back.
//
//   swift scripts/generate-art.swift
//       writes the app icon, at every size, into the asset catalog.
//   swift scripts/generate-art.swift dmg-background <out-dir> <width> <height> <icon-size> \
//       <text-size> <app-x> <app-y> <apps-x> <apps-y>
//       writes the DMG window background as background.png and background@2x.png.
//       Coordinates are Finder's: points, origin top-left, positions are icon centres.
import AppKit

func rgb(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat) -> CGColor {
    CGColor(srgbRed: r, green: g, blue: b, alpha: 1)
}

// Colours from Macd/DiskMap/UI/Palette.swift.
let background = rgb(0.09, 0.10, 0.13)
let code = rgb(0.33, 0.45, 0.72)
let toolchain = rgb(0.30, 0.58, 0.42)
let synced = rgb(0.25, 0.58, 0.63)
let media = rgb(0.52, 0.37, 0.68)
let agentScratch = rgb(0.70, 0.46, 0.30)
let amber = rgb(0.95, 0.72, 0.30)

func context(_ width: Int, _ height: Int) -> CGContext {
    CGContext(
        data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
        space: CGColorSpace(name: CGColorSpace.sRGB)!,
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
    )!
}

func writePNG(_ image: CGImage, to url: URL) throws {
    try NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])!.write(to: url)
}

/// Diagonal stripes in `color`, clipped to `path`.
func hatch(_ ctx: CGContext, _ path: CGPath, in rect: CGRect, color: CGColor, width: CGFloat, spacing: CGFloat) {
    ctx.saveGState()
    ctx.addPath(path)
    ctx.clip()
    ctx.setStrokeColor(color)
    ctx.setLineWidth(width)
    var offset = rect.minX - rect.height
    while offset < rect.maxX {
        ctx.move(to: CGPoint(x: offset, y: rect.minY))
        ctx.addLine(to: CGPoint(x: offset + rect.height, y: rect.maxY))
        offset += spacing
    }
    ctx.strokePath()
    ctx.restoreGState()
}

// MARK: - App icon

struct Tile {
    let x, y, w, h: CGFloat  // fractions of the treemap area, origin top-left
    let color: CGColor
    var hatched = false
}

func writeIcon() throws {
    let appIconSet = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent()
        .appendingPathComponent("Macd/Resources/Assets.xcassets/AppIcon.appiconset")

    // macOS 11+ icon grid: an 824 px rounded square centred on a 1024 canvas. macOS 15
    // doesn't mask app icons, so the shape is drawn here.
    let body = CGRect(x: 100, y: 100, width: 824, height: 824)
    let tiles = [
        Tile(x: 0, y: 0, w: 0.58, h: 0.62, color: code),
        Tile(x: 0.58, y: 0, w: 0.42, h: 0.38, color: toolchain),
        Tile(x: 0.58, y: 0.38, w: 0.42, h: 0.24, color: synced),
        Tile(x: 0, y: 0.62, w: 0.36, h: 0.38, color: media),
        Tile(x: 0.36, y: 0.62, w: 0.64, h: 0.38, color: amber, hatched: true),
    ]

    let ctx = context(1024, 1024)
    ctx.addPath(CGPath(roundedRect: body, cornerWidth: 185, cornerHeight: 185, transform: nil))
    ctx.setFillColor(background)
    ctx.fillPath()

    let area = body.insetBy(dx: 96, dy: 96)
    let gap: CGFloat = 26
    for tile in tiles {
        // Flip y: tiles are laid out top-down, CoreGraphics draws bottom-up.
        let rect = CGRect(
            x: area.minX + tile.x * area.width,
            y: area.maxY - (tile.y + tile.h) * area.height,
            width: tile.w * area.width,
            height: tile.h * area.height
        ).insetBy(dx: gap / 2, dy: gap / 2)
        let path = CGPath(roundedRect: rect, cornerWidth: 34, cornerHeight: 34, transform: nil)
        ctx.addPath(path)
        ctx.setFillColor(tile.color)
        ctx.fillPath()
        if tile.hatched {
            hatch(ctx, path, in: rect, color: background.copy(alpha: 0.28)!, width: 20, spacing: 58)
        }
    }
    let master = ctx.makeImage()!

    // Matches the filenames in AppIcon.appiconset/Contents.json.
    for points in [16, 32, 128, 256, 512] {
        for scale in [1, 2] {
            let pixels = points * scale
            let small = context(pixels, pixels)
            small.interpolationQuality = .high
            small.draw(master, in: CGRect(x: 0, y: 0, width: pixels, height: pixels))
            try writePNG(small.makeImage()!, to: appIconSet.appendingPathComponent("icon_\(points)x\(points)\(scale == 2 ? "@2x" : "").png"))
        }
    }
    print("Wrote app icon to \(appIconSet.path)")
}

// MARK: - DMG background

struct DMGLayout {
    let width, height, iconSize, textSize: CGFloat
    let app, apps: CGPoint  // icon centres, top-left origin
}

// Finder draws names in black over a picture background, even in Dark mode (checked on
// macOS 26), so a light pill gives the most contrast.
let pillColor = rgb(0.90, 0.91, 0.93)

/// Extra canvas below the layout. Finder anchors the picture top-left and paints white past
/// its edge, so this covers any title bar shorter than the 32 pt make-dmg.sh allows for.
let bottomBleed: CGFloat = 32

func drawDMGBackground(_ layout: DMGLayout, scale: CGFloat) -> CGImage {
    let ctx = context(Int(layout.width * scale), Int((layout.height + bottomBleed) * scale))
    // Work in Finder's points with a top-left origin.
    ctx.scaleBy(x: scale, y: scale)
    ctx.translateBy(x: 0, y: layout.height + bottomBleed)
    ctx.scaleBy(x: 1, y: -1)
    let ns = NSGraphicsContext(cgContext: ctx, flipped: true)
    NSGraphicsContext.current = ns

    ctx.setFillColor(background)
    ctx.fill(CGRect(x: 0, y: 0, width: layout.width, height: layout.height + bottomBleed))

    // Faint treemap tiles framing the top and bottom edges. The bottom strip sits in the
    // last 28 pt, which Finder's path bar covers whole when a user has it switched on.
    let w = layout.width, h = layout.height
    let frameTiles: [(CGRect, CGColor, CGFloat)] = [
        (CGRect(x: 0.02, y: 0.035, width: 0.23, height: 0.19), code, 0.16),
        (CGRect(x: 0.26, y: 0.035, width: 0.135, height: 0.12), toolchain, 0.16),
        (CGRect(x: 0.405, y: 0.035, width: 0.18, height: 0.12), synced, 0.14),
        (CGRect(x: 0.595, y: 0.035, width: 0.385, height: 0.08), media, 0.12),
        (CGRect(x: 0.26, y: 0.17, width: 0.325, height: 0.055), agentScratch, 0.10),
        (CGRect(x: 0.595, y: 0.13, width: 0.18, height: 0.095), code, 0.10),
        (CGRect(x: 0.785, y: 0.13, width: 0.195, height: 0.095), toolchain, 0.10),
        (CGRect(x: 0.02, y: 0.93, width: 0.30, height: 0.05), media, 0.14),
        (CGRect(x: 0.33, y: 0.93, width: 0.21, height: 0.05), synced, 0.14),
        (CGRect(x: 0.55, y: 0.93, width: 0.18, height: 0.05), code, 0.12),
        (CGRect(x: 0.74, y: 0.93, width: 0.24, height: 0.05), toolchain, 0.12),
    ]
    for (unit, color, alpha) in frameTiles {
        let rect = CGRect(x: unit.minX * w, y: unit.minY * h, width: unit.width * w, height: unit.height * h)
        ctx.addPath(CGPath(roundedRect: rect, cornerWidth: 6, cornerHeight: 6, transform: nil))
        ctx.setFillColor(color.copy(alpha: alpha)!)
        ctx.fillPath()
    }

    // The amber hatched arrow between the two icons.
    let gap: CGFloat = 26
    let arrow = CGRect(
        x: layout.app.x + layout.iconSize / 2 + gap,
        y: layout.app.y - 17,
        width: layout.apps.x - layout.app.x - layout.iconSize - 2 * gap,
        height: 34
    )
    let headStart = arrow.maxX - arrow.height * 0.85
    let arrowPath = CGMutablePath()
    arrowPath.addLines(between: [
        CGPoint(x: arrow.minX, y: arrow.midY - arrow.height * 0.2),
        CGPoint(x: headStart, y: arrow.midY - arrow.height * 0.2),
        CGPoint(x: headStart, y: arrow.minY),
        CGPoint(x: arrow.maxX, y: arrow.midY),
        CGPoint(x: headStart, y: arrow.maxY),
        CGPoint(x: headStart, y: arrow.midY + arrow.height * 0.2),
        CGPoint(x: arrow.minX, y: arrow.midY + arrow.height * 0.2),
    ])
    arrowPath.closeSubpath()
    ctx.addPath(arrowPath)
    ctx.setFillColor(amber)
    ctx.fillPath()
    hatch(ctx, arrowPath, in: arrow, color: rgb(0.65, 0.49, 0.20), width: 5, spacing: 12)

    // Pills behind the names Finder draws under each icon. The app's is sized for "mac'd.app",
    // since Finder's "Show all filename extensions" setting overrides the hidden extension.
    let labelFont = NSFont.systemFont(ofSize: layout.textSize)
    for (name, centre) in [("mac'd.app", layout.app), ("Applications", layout.apps)] {
        let textWidth = (name as NSString).size(withAttributes: [.font: labelFont]).width
        let pill = CGRect(
            x: centre.x - textWidth / 2 - 9,
            y: centre.y + layout.iconSize / 2 + 8,
            width: textWidth + 18,
            height: layout.textSize + 7
        )
        ctx.addPath(CGPath(roundedRect: pill, cornerWidth: pill.height / 2, cornerHeight: pill.height / 2, transform: nil))
        ctx.setFillColor(pillColor)
        ctx.fillPath()
    }

    // Two lines of copy, centred under the pair.
    let lines: [(String, NSFont, NSColor)] = [
        ("Drag mac'd into Applications", .systemFont(ofSize: 14, weight: .medium), NSColor(srgbRed: 0.79, green: 0.80, blue: 0.84, alpha: 1)),
        ("Open it from Applications. It lives in your menu bar.", .systemFont(ofSize: 12), NSColor(srgbRed: 0.54, green: 0.56, blue: 0.61, alpha: 1)),
    ]
    var y = layout.app.y + layout.iconSize / 2 + layout.textSize + 28
    for (text, font, color) in lines {
        let attributes: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: color]
        let size = (text as NSString).size(withAttributes: attributes)
        (text as NSString).draw(at: CGPoint(x: (layout.width - size.width) / 2, y: y), withAttributes: attributes)
        y += size.height + 6
    }

    NSGraphicsContext.current = nil
    return ctx.makeImage()!
}

func writeDMGBackground(_ args: [String]) throws {
    let numbers = args.dropFirst().compactMap { Double($0) }.map { CGFloat($0) }
    guard args.count == 9, numbers.count == 8 else {
        FileHandle.standardError.write(Data("usage: generate-art.swift dmg-background <out-dir> <width> <height> <icon-size> <text-size> <app-x> <app-y> <apps-x> <apps-y>\n".utf8))
        exit(64)
    }
    let layout = DMGLayout(
        width: numbers[0], height: numbers[1], iconSize: numbers[2], textSize: numbers[3],
        app: CGPoint(x: numbers[4], y: numbers[5]), apps: CGPoint(x: numbers[6], y: numbers[7])
    )
    let outDir = URL(fileURLWithPath: args[0])
    try FileManager.default.createDirectory(at: outDir, withIntermediateDirectories: true)
    for (scale, name) in [(CGFloat(1), "background.png"), (2, "background@2x.png")] {
        let image = drawDMGBackground(layout, scale: scale)
        precondition(image.width == Int(layout.width * scale) && image.height == Int((layout.height + bottomBleed) * scale), "wrong size for \(name)")
        try writePNG(image, to: outDir.appendingPathComponent(name))
    }
    print("Wrote DMG background to \(outDir.path)")
}

let args = Array(CommandLine.arguments.dropFirst())
if args.first == "dmg-background" {
    try writeDMGBackground(Array(args.dropFirst()))
} else {
    try writeIcon()
}
