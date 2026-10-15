#!/usr/bin/env swift
// Draws mac'd's app icon: a treemap in the Disk Map's colours, the amber hatch marking
// space you can get back. Writes every size into the asset catalog.
// Usage: swift scripts/generate-icon.swift
import AppKit

let appIconSet = URL(fileURLWithPath: #filePath)
    .deletingLastPathComponent().deletingLastPathComponent()
    .appendingPathComponent("Macd/Resources/Assets.xcassets/AppIcon.appiconset")

let canvas: CGFloat = 1024
// macOS 11+ icon grid: an 824 px rounded square centred on the canvas. macOS 15 doesn't
// mask app icons, so the shape is drawn here.
let body = CGRect(x: 100, y: 100, width: 824, height: 824)
let bodyRadius: CGFloat = 185

func rgb(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat) -> CGColor {
    CGColor(srgbRed: r, green: g, blue: b, alpha: 1)
}

// Colours from Macd/DiskMap/UI/Palette.swift.
let background = rgb(0.09, 0.10, 0.13)

struct Tile {
    let x, y, w, h: CGFloat  // fractions of the treemap area, origin top-left
    let color: CGColor
    var hatched = false
}

let tiles = [
    Tile(x: 0, y: 0, w: 0.58, h: 0.62, color: rgb(0.33, 0.45, 0.72)),       // code
    Tile(x: 0.58, y: 0, w: 0.42, h: 0.38, color: rgb(0.30, 0.58, 0.42)),    // toolchain
    Tile(x: 0.58, y: 0.38, w: 0.42, h: 0.24, color: rgb(0.25, 0.58, 0.63)), // synced
    Tile(x: 0, y: 0.62, w: 0.36, h: 0.38, color: rgb(0.52, 0.37, 0.68)),    // media
    Tile(x: 0.36, y: 0.62, w: 0.64, h: 0.38, color: rgb(0.95, 0.72, 0.30), hatched: true),
]

func context(_ size: Int) -> CGContext {
    CGContext(
        data: nil, width: size, height: size, bitsPerComponent: 8, bytesPerRow: 0,
        space: CGColorSpace(name: CGColorSpace.sRGB)!,
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
    )!
}

func drawMaster() -> CGImage {
    let ctx = context(Int(canvas))
    ctx.addPath(CGPath(roundedRect: body, cornerWidth: bodyRadius, cornerHeight: bodyRadius, transform: nil))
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
            ctx.saveGState()
            ctx.addPath(path)
            ctx.clip()
            ctx.setStrokeColor(background.copy(alpha: 0.28)!)
            ctx.setLineWidth(20)
            var offset = rect.minX - rect.height
            while offset < rect.maxX {
                ctx.move(to: CGPoint(x: offset, y: rect.minY))
                ctx.addLine(to: CGPoint(x: offset + rect.height, y: rect.maxY))
                offset += 58
            }
            ctx.strokePath()
            ctx.restoreGState()
        }
    }
    return ctx.makeImage()!
}

let master = drawMaster()
// Matches the filenames in AppIcon.appiconset/Contents.json.
for points in [16, 32, 128, 256, 512] {
    for scale in [1, 2] {
        let pixels = points * scale
        let ctx = context(pixels)
        ctx.interpolationQuality = .high
        ctx.draw(master, in: CGRect(x: 0, y: 0, width: pixels, height: pixels))
        let name = "icon_\(points)x\(points)\(scale == 2 ? "@2x" : "").png"
        let png = NSBitmapImageRep(cgImage: ctx.makeImage()!).representation(using: .png, properties: [:])!
        try png.write(to: appIconSet.appendingPathComponent(name))
    }
}
print("Wrote app icon to \(appIconSet.path)")
