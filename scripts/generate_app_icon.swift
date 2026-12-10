#!/usr/bin/env swift
import AppKit
import Foundation

// Generates Icon #1: Crystal Liquid Glass DockNest Logo (1024px PNG + macOS .icns)
guard CommandLine.arguments.count >= 3 else {
    fputs("Usage: generate_app_icon.swift <output_png> <output_icns>\n", stderr)
    exit(1)
}

let pngOutPath = CommandLine.arguments[1]
let icnsOutPath = CommandLine.arguments[2]

func renderCrystalLogo(size px: Int) -> NSBitmapImageRep {
    let rep = NSBitmapImageRep(
        bitmapDataPlanes: nil,
        pixelsWide: px,
        pixelsHigh: px,
        bitsPerSample: 8,
        samplesPerPixel: 4,
        hasAlpha: true,
        isPlanar: false,
        colorSpaceName: .deviceRGB,
        bytesPerRow: 0,
        bitsPerPixel: 0
    )!

    NSGraphicsContext.saveGraphicsState()
    let ctx = NSGraphicsContext(bitmapImageRep: rep)!
    NSGraphicsContext.current = ctx
    let cg = ctx.cgContext
    cg.interpolationQuality = .high

    let s = CGFloat(px)
    let scale = s / 1024.0

    // Pure frosted crystal white squircle plate
    let plateRect = NSRect(x: 92 * scale, y: 92 * scale, width: 840 * scale, height: 840 * scale)
    let platePath = NSBezierPath(roundedRect: plateRect, xRadius: 204 * scale, yRadius: 204 * scale)

    cg.saveGState()
    let shadow = NSShadow()
    shadow.shadowColor = NSColor(calibratedRed: 0.06, green: 0.09, blue: 0.16, alpha: 0.20)
    shadow.shadowOffset = NSSize(width: 0, height: -20 * scale)
    shadow.shadowBlurRadius = 38 * scale
    shadow.set()

    let bgGrad = NSGradient(
        starting: NSColor(calibratedRed: 1.00, green: 1.00, blue: 1.00, alpha: 0.98),
        ending: NSColor(calibratedRed: 0.86, green: 0.91, blue: 0.97, alpha: 0.96)
    )!
    bgGrad.draw(in: platePath, angle: -52)
    cg.restoreGState()

    // Inner white specular rim
    NSColor.white.withAlphaComponent(0.95).setStroke()
    platePath.lineWidth = 14 * scale
    platePath.stroke()

    // 4 translucent liquid-glass rounded squares inside (2x2)
    let pad = 104 * scale
    let gap = 64 * scale
    let cell = (plateRect.width - pad * 2 - gap) / 2.0

    let tiles: [(NSPoint, NSColor, NSColor)] = [
        // Top-Left: Fresh Apple Green
        (
            NSPoint(x: plateRect.minX + pad, y: plateRect.maxY - pad - cell),
            NSColor(calibratedRed: 0.25, green: 0.84, blue: 0.42, alpha: 0.90),
            NSColor(calibratedRed: 0.14, green: 0.72, blue: 0.34, alpha: 0.94)
        ),
        // Top-Right: Crisp Apple Blue
        (
            NSPoint(x: plateRect.minX + pad + cell + gap, y: plateRect.maxY - pad - cell),
            NSColor(calibratedRed: 0.08, green: 0.56, blue: 1.00, alpha: 0.88),
            NSColor(calibratedRed: 0.00, green: 0.44, blue: 0.96, alpha: 0.94)
        ),
        // Bottom-Left: Coral Orange
        (
            NSPoint(x: plateRect.minX + pad, y: plateRect.minY + pad),
            NSColor(calibratedRed: 1.00, green: 0.48, blue: 0.28, alpha: 0.90),
            NSColor(calibratedRed: 0.95, green: 0.34, blue: 0.18, alpha: 0.94)
        ),
        // Bottom-Right: Indigo Violet
        (
            NSPoint(x: plateRect.minX + pad + cell + gap, y: plateRect.minY + pad),
            NSColor(calibratedRed: 0.42, green: 0.40, blue: 0.92, alpha: 0.88),
            NSColor(calibratedRed: 0.31, green: 0.29, blue: 0.82, alpha: 0.94)
        )
    ]

    for (origin, topC, botC) in tiles {
        let r = NSRect(origin: origin, size: NSSize(width: cell, height: cell))
        let p = NSBezierPath(roundedRect: r, xRadius: 78 * scale, yRadius: 78 * scale)

        cg.saveGState()
        let tShadow = NSShadow()
        tShadow.shadowColor = botC.withAlphaComponent(0.26)
        tShadow.shadowOffset = NSSize(width: 0, height: -10 * scale)
        tShadow.shadowBlurRadius = 18 * scale
        tShadow.set()
        NSGradient(starting: topC, ending: botC)!.draw(in: p, angle: -90)
        cg.restoreGState()

        // Top crystal refraction sheen on each mini tile
        cg.saveGState()
        p.addClip()
        let sheen = NSRect(x: r.minX, y: r.maxY - r.height * 0.46, width: r.width, height: r.height * 0.46)
        NSGradient(
            starting: NSColor.white.withAlphaComponent(0.36),
            ending: NSColor.white.withAlphaComponent(0.0)
        )!.draw(in: sheen, angle: -90)
        cg.restoreGState()
    }

    // Water-drop glossy red notification badge at top-right
    let badgeD = 236 * scale
    let badgeRect = NSRect(
        x: plateRect.maxX - badgeD * 0.68,
        y: plateRect.maxY - badgeD * 0.68,
        width: badgeD,
        height: badgeD
    )
    let badgePath = NSBezierPath(ovalIn: badgeRect)

    cg.saveGState()
    let bShadow = NSShadow()
    bShadow.shadowColor = NSColor(calibratedRed: 0.92, green: 0.12, blue: 0.14, alpha: 0.42)
    bShadow.shadowOffset = NSSize(width: 0, height: -12 * scale)
    bShadow.shadowBlurRadius = 24 * scale
    bShadow.set()
    NSGradient(
        starting: NSColor(calibratedRed: 1.00, green: 0.36, blue: 0.30, alpha: 1.0),
        ending: NSColor(calibratedRed: 0.90, green: 0.11, blue: 0.14, alpha: 1.0)
    )!.draw(in: badgePath, angle: -90)
    cg.restoreGState()

    // Specular drop highlight inside red badge
    cg.saveGState()
    badgePath.addClip()
    let dropSheen = NSRect(x: badgeRect.minX, y: badgeRect.midY, width: badgeRect.width, height: badgeRect.height * 0.5)
    NSGradient(
        starting: NSColor.white.withAlphaComponent(0.34),
        ending: NSColor.white.withAlphaComponent(0.0)
    )!.draw(in: dropSheen, angle: -90)
    cg.restoreGState()

    NSColor.white.withAlphaComponent(0.98).setStroke()
    badgePath.lineWidth = 22 * scale
    badgePath.stroke()

    NSGraphicsContext.restoreGraphicsState()
    return rep
}

let mainRep = renderCrystalLogo(size: 1024)
let pngURL = URL(fileURLWithPath: pngOutPath)
try FileManager.default.createDirectory(at: pngURL.deletingLastPathComponent(), withIntermediateDirectories: true)
try mainRep.representation(using: .png, properties: [:])!.write(to: pngURL)

let iconsetDir = FileManager.default.temporaryDirectory
    .appendingPathComponent("DockNestIcon_\(UUID().uuidString).iconset", isDirectory: true)
defer { try? FileManager.default.removeItem(at: iconsetDir) }
try FileManager.default.createDirectory(at: iconsetDir, withIntermediateDirectories: true)

let specs: [(String, Int)] = [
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

for (name, px) in specs {
    let rep = renderCrystalLogo(size: px)
    try rep.representation(using: .png, properties: [:])!.write(to: iconsetDir.appendingPathComponent(name))
}

let icnsURL = URL(fileURLWithPath: icnsOutPath)
try FileManager.default.createDirectory(at: icnsURL.deletingLastPathComponent(), withIntermediateDirectories: true)

let proc = Process()
proc.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
proc.arguments = ["-c", "icns", iconsetDir.path, "-o", icnsURL.path]
try proc.run()
proc.waitUntilExit()
exit(proc.terminationStatus)
