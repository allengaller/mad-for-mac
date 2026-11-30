#!/usr/bin/env swift
import AppKit
import CoreGraphics

// Renders the "angry face" mark — same geometry as MadLogo in
// WelcomeScreen.swift — into every macOS AppIcon slot. Run via `make icon`.

let outDir = URL(fileURLWithPath: CommandLine.arguments.count > 1
    ? CommandLine.arguments[1]
    : "MadReader/Assets.xcassets/AppIcon.appiconset")

let ink = CGColor(srgbRed: 0.17, green: 0.08, blue: 0.04, alpha: 1)
let red = CGColor(srgbRed: 0.94, green: 0.16, blue: 0.12, alpha: 1)

/// Draws the mark into a square canvas of `size` pixels. The 96-pt design
/// space maps to 86% of the canvas, leaving a macOS-style margin.
func render(size: Int) -> CGImage? {
    let side = CGFloat(size)
    guard let ctx = CGContext(
        data: nil, width: size, height: size, bitsPerComponent: 8, bytesPerRow: 0,
        space: CGColorSpace(name: CGColorSpace.sRGB)!,
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }

    // SwiftUI's coordinate space is y-down; flip so the design translates 1:1.
    ctx.translateBy(x: 0, y: side)
    ctx.scaleBy(x: 1, y: -1)
    let scale = side * 0.86 / 96
    ctx.translateBy(x: side * 0.07, y: side * 0.07)
    ctx.scaleBy(x: scale, y: scale)

    func faceRect(inset: CGFloat) -> CGRect {
        CGRect(x: inset, y: inset, width: 96 - 2 * inset, height: 96 - 2 * inset)
    }

    // Face: hot red circle, flat ink outline drawn inside (strokeBorder).
    ctx.setFillColor(red)
    ctx.addEllipse(in: faceRect(inset: 2))
    ctx.fillPath()
    ctx.setStrokeColor(ink)
    ctx.setLineWidth(5)
    ctx.addEllipse(in: faceRect(inset: 4.5))
    ctx.strokePath()

    // Brows: 28x8 rounded bars at ±19/-21, rotated ±20°.
    for (dx, degrees) in [(-19.0, 20.0), (19.0, -20.0)] {
        ctx.saveGState()
        ctx.translateBy(x: 48 + dx, y: 48 - 21)
        ctx.rotate(by: degrees * .pi / 180)
        ctx.addPath(CGPath(roundedRect: CGRect(x: -14, y: -4, width: 28, height: 8),
                           cornerWidth: 4, cornerHeight: 4, transform: nil))
        ctx.setFillColor(ink)
        ctx.fillPath()
        ctx.restoreGState()
    }

    // Eyes: 9x12 ellipses at ±15/-3.
    ctx.setFillColor(ink)
    for dx in [-15.0, 15.0] {
        ctx.addEllipse(in: CGRect(x: 48 + dx - 4.5, y: 48 - 3 - 6, width: 9, height: 12))
    }
    ctx.fillPath()

    // Frown: plain arc, stroke only, 38x16 frame centered at y+18.
    ctx.saveGState()
    ctx.translateBy(x: 48, y: 48 + 18)
    let mouth = CGMutablePath()
    mouth.move(to: CGPoint(x: -15, y: 7))
    mouth.addQuadCurve(to: CGPoint(x: 15, y: 7), control: CGPoint(x: 0, y: -6))
    ctx.addPath(mouth)
    ctx.setStrokeColor(ink)
    ctx.setLineWidth(6)
    ctx.setLineCap(.round)
    ctx.strokePath()
    ctx.restoreGState()

    return ctx.makeImage()
}

// (pixel size, file name, point size, scale) — the standard macOS matrix.
let variants: [(px: Int, file: String, size: String, scale: String)] = [
    (16, "icon_16x16.png", "16x16", "1x"),
    (32, "icon_16x16@2x.png", "16x16", "2x"),
    (32, "icon_32x32.png", "32x32", "1x"),
    (64, "icon_32x32@2x.png", "32x32", "2x"),
    (128, "icon_128x128.png", "128x128", "1x"),
    (256, "icon_128x128@2x.png", "128x128", "2x"),
    (256, "icon_256x256.png", "256x256", "1x"),
    (512, "icon_256x256@2x.png", "256x256", "2x"),
    (512, "icon_512x512.png", "512x512", "1x"),
    (1024, "icon_512x512@2x.png", "512x512", "2x"),
]

try FileManager.default.createDirectory(at: outDir, withIntermediateDirectories: true)

for variant in variants {
    guard let image = render(size: variant.px),
          let png = NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])
    else { fatalError("render failed at \(variant.px)px") }
    try png.write(to: outDir.appendingPathComponent(variant.file))
}

let images: [[String: Any]] = variants.map {
    ["filename": $0.file, "idiom": "mac", "scale": $0.scale, "size": $0.size]
}
let contents: [String: Any] = ["images": images, "info": ["author": "xcode", "version": 1]]
let json = try JSONSerialization.data(withJSONObject: contents,
                                      options: [.prettyPrinted, .sortedKeys])
try json.write(to: outDir.appendingPathComponent("Contents.json"))

print("Generated \(variants.count) icons in \(outDir.path)")