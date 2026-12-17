#!/usr/bin/env swift
import AppKit
import CoreGraphics
import Foundation

// Renders a crisp native macOS Big Sur / Sonoma / Sequoia squircle App Icon for Teamora
// and exports either a multi-resolution `.icns` bundle (via `iconutil`) or a 512x512 PNG.

let args = CommandLine.arguments
var outputIcnsPath: String?
var outputPngPath: String?

var i = 1
while i < args.count {
    switch args[i] {
    case "--output-icns":
        if i + 1 < args.count { outputIcnsPath = args[i + 1]; i += 1 }
    case "--output-png":
        if i + 1 < args.count { outputPngPath = args[i + 1]; i += 1 }
    default:
        break
    }
    i += 1
}

if outputIcnsPath == nil && outputPngPath == nil {
    outputIcnsPath = "build/Teamora.icns"
}

func renderIcon(pixelSize: Int) -> NSImage {
    let size = CGFloat(pixelSize)
    let rep = NSBitmapImageRep(
        bitmapDataPlanes: nil,
        pixelsWide: pixelSize,
        pixelsHigh: pixelSize,
        bitsPerSample: 8,
        samplesPerPixel: 4,
        hasAlpha: true,
        isPlanar: false,
        colorSpaceName: .deviceRGB,
        bytesPerRow: 0,
        bitsPerPixel: 0
    )!

    let ctx = NSGraphicsContext(bitmapImageRep: rep)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = ctx
    let cg = ctx.cgContext

    cg.setAllowsAntialiasing(true)
    cg.setShouldAntialias(true)

    // macOS standard squircle margin (~9.7% inset so icon matches Apple's grid)
    let inset = size * 0.085
    let rect = CGRect(x: inset, y: inset, width: size - inset * 2, height: size - inset * 2)
    let cornerRadius = rect.width * 0.225
    let squircle = CGPath(roundedRect: rect, cornerWidth: cornerRadius, cornerHeight: cornerRadius, transform: nil)

    // Subtle outer drop shadow
    cg.saveGState()
    cg.setShadow(offset: CGSize(width: 0, height: -size * 0.02), blur: size * 0.04, color: NSColor.black.withAlphaComponent(0.32).cgColor)
    cg.addPath(squircle)
    cg.setFillColor(NSColor(calibratedRed: 0.28, green: 0.24, blue: 0.72, alpha: 1).cgColor)
    cg.fillPath()
    cg.restoreGState()

    // Clip to squircle for rich layered background
    cg.saveGState()
    cg.addPath(squircle)
    cg.clip()

    // Vibrant indigo -> violet -> deep cobalt gradient
    let colorSpace = CGColorSpaceCreateDeviceRGB()
    let bgColors = [
        CGColor(red: 0.17, green: 0.22, blue: 0.68, alpha: 1.0),
        CGColor(red: 0.36, green: 0.32, blue: 0.85, alpha: 1.0),
        CGColor(red: 0.56, green: 0.27, blue: 0.92, alpha: 1.0)
    ] as CFArray
    let bgGradient = CGGradient(colorsSpace: colorSpace, colors: bgColors, locations: [0.0, 0.52, 1.0])!
    cg.drawLinearGradient(
        bgGradient,
        start: CGPoint(x: rect.minX, y: rect.minY),
        end: CGPoint(x: rect.maxX, y: rect.maxY),
        options: []
    )

    // Soft top-right radial aura glow
    let glowColors = [
        CGColor(red: 0.42, green: 0.86, blue: 1.0, alpha: 0.48),
        CGColor(red: 0.42, green: 0.86, blue: 1.0, alpha: 0.0)
    ] as CFArray
    let glowGrad = CGGradient(colorsSpace: colorSpace, colors: glowColors, locations: [0.0, 1.0])!
    cg.drawRadialGradient(
        glowGrad,
        startCenter: CGPoint(x: rect.maxX - rect.width * 0.22, y: rect.maxY - rect.height * 0.18),
        startRadius: 0,
        endCenter: CGPoint(x: rect.maxX - rect.width * 0.22, y: rect.maxY - rect.height * 0.18),
        endRadius: rect.width * 0.62,
        options: []
    )

    // Secondary frosted back chat card (multi-tenant collaboration motif)
    let backCard = CGRect(
        x: rect.minX + rect.width * 0.36,
        y: rect.minY + rect.height * 0.36,
        width: rect.width * 0.44,
        height: rect.height * 0.38
    )
    let backPath = CGPath(roundedRect: backCard, cornerWidth: rect.width * 0.09, cornerHeight: rect.width * 0.09, transform: nil)
    cg.addPath(backPath)
    cg.setFillColor(CGColor(red: 1.0, green: 1.0, blue: 1.0, alpha: 0.22))
    cg.fillPath()
    cg.addPath(backPath)
    cg.setStrokeColor(CGColor(red: 1.0, green: 1.0, blue: 1.0, alpha: 0.35))
    cg.setLineWidth(size * 0.008)
    cg.strokePath()

    // Foreground luminous chat bubble card with speech tail
    let frontCard = CGRect(
        x: rect.minX + rect.width * 0.19,
        y: rect.minY + rect.height * 0.24,
        width: rect.width * 0.52,
        height: rect.height * 0.44
    )
    let frontPath = CGPath(roundedRect: frontCard, cornerWidth: rect.width * 0.11, cornerHeight: rect.width * 0.11, transform: nil)

    cg.saveGState()
    cg.setShadow(offset: CGSize(width: 0, height: -size * 0.025), blur: size * 0.05, color: NSColor.black.withAlphaComponent(0.28).cgColor)
    cg.addPath(frontPath)
    cg.setFillColor(CGColor(red: 1.0, green: 1.0, blue: 1.0, alpha: 0.96))
    cg.fillPath()
    cg.restoreGState()

    // Geometric "T" monogram carved in vibrant indigo inside the foreground bubble
    let tBarTop = CGRect(
        x: frontCard.minX + frontCard.width * 0.21,
        y: frontCard.minY + frontCard.height * 0.60,
        width: frontCard.width * 0.58,
        height: frontCard.height * 0.15
    )
    let tStem = CGRect(
        x: frontCard.midX - frontCard.width * 0.085,
        y: frontCard.minY + frontCard.height * 0.20,
        width: frontCard.width * 0.17,
        height: frontCard.height * 0.52
    )
    let tPath = CGMutablePath()
    tPath.addRoundedRect(in: tBarTop, cornerWidth: tBarTop.height * 0.45, cornerHeight: tBarTop.height * 0.45)
    tPath.addRoundedRect(in: tStem, cornerWidth: tStem.width * 0.45, cornerHeight: tStem.width * 0.45)

    cg.saveGState()
    cg.addPath(tPath)
    cg.clip()
    let tColors = [
        CGColor(red: 0.26, green: 0.28, blue: 0.78, alpha: 1.0),
        CGColor(red: 0.50, green: 0.24, blue: 0.88, alpha: 1.0)
    ] as CFArray
    let tGrad = CGGradient(colorsSpace: colorSpace, colors: tColors, locations: [0.0, 1.0])!
    cg.drawLinearGradient(
        tGrad,
        start: CGPoint(x: frontCard.minX, y: frontCard.minY),
        end: CGPoint(x: frontCard.maxX, y: frontCard.maxY),
        options: []
    )
    cg.restoreGState()

    // Live emerald presence dot on top-right of the secondary card
    let dotSize = rect.width * 0.13
    let dotRect = CGRect(
        x: backCard.maxX - dotSize * 0.65,
        y: backCard.maxY - dotSize * 0.65,
        width: dotSize,
        height: dotSize
    )
    cg.setFillColor(CGColor(red: 0.16, green: 0.85, blue: 0.49, alpha: 1.0))
    cg.fillEllipse(in: dotRect)
    cg.setStrokeColor(CGColor(red: 1.0, green: 1.0, blue: 1.0, alpha: 0.92))
    cg.setLineWidth(size * 0.015)
    cg.strokeEllipse(in: dotRect)

    // Subtle glass rim highlight on squircle border
    cg.addPath(squircle)
    cg.setStrokeColor(CGColor(red: 1.0, green: 1.0, blue: 1.0, alpha: 0.24))
    cg.setLineWidth(size * 0.012)
    cg.strokePath()

    cg.restoreGState()
    NSGraphicsContext.restoreGraphicsState()

    let image = NSImage(size: NSSize(width: pixelSize, height: pixelSize))
    image.addRepresentation(rep)
    return image
}

func savePNG(_ image: NSImage, to url: URL, pixelSize: Int) throws {
    guard let tiff = image.tiffRepresentation,
          let rep = NSBitmapImageRep(data: tiff),
          let png = rep.representation(using: .png, properties: [:]) else {
        throw NSError(domain: "TeamoraIcon", code: 1, userInfo: [NSLocalizedDescriptionKey: "Failed encoding PNG"])
    }
    try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
    try png.write(to: url)
}

if let pngOut = outputPngPath {
    let img = renderIcon(pixelSize: 512)
    try savePNG(img, to: URL(fileURLWithPath: pngOut), pixelSize: 512)
    print("Generated PNG icon at \(pngOut)")
}

if let icnsOut = outputIcnsPath {
    let tmpDir = FileManager.default.temporaryDirectory.appendingPathComponent("Teamora-\(UUID().uuidString).iconset", isDirectory: true)
    try FileManager.default.createDirectory(at: tmpDir, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: tmpDir) }

    let sizes: [(name: String, px: Int)] = [
        ("icon_16x16.png", 16),
        ("icon_16x16@2x.png", 32),
        ("icon_32x32.png", 32),
        ("icon_32x32@2x.png", 64),
        ("icon_128x128.png", 128),
        ("icon_128x128@2x.png", 256),
        ("icon_256x256.png", 256),
        ("icon_256x256@2x.png", 512),
        ("icon_512x512.png", 512),
        ("icon_512x512@2x.png", 1024)
    ]

    for entry in sizes {
        let img = renderIcon(pixelSize: entry.px)
        try savePNG(img, to: tmpDir.appendingPathComponent(entry.name), pixelSize: entry.px)
    }

    let icnsURL = URL(fileURLWithPath: icnsOut)
    try FileManager.default.createDirectory(at: icnsURL.deletingLastPathComponent(), withIntermediateDirectories: true)

    let proc = Process()
    proc.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
    proc.arguments = ["-c", "icns", tmpDir.path, "-o", icnsURL.path]
    try proc.run()
    proc.waitUntilExit()
    guard proc.terminationStatus == 0 else {
        fputs("iconutil failed with status \(proc.terminationStatus)\n", stderr)
        exit(1)
    }
    print("Generated ICNS icon at \(icnsOut)")
}
