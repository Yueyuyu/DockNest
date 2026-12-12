import AppKit
import Foundation

@MainActor
enum DockTileRenderer {
    static let suggestedSymbols: [(name: String, label: String)] = [
        ("bubble.left.and.bubble.right.fill", "Chat"),
        ("sparkles", "AI"),
        ("hammer.fill", "Dev"),
        ("briefcase.fill", "Work"),
        ("paintbrush.fill", "Design"),
        ("play.rectangle.fill", "Media"),
        ("folder.fill", "Folder"),
        ("star.fill", "Star")
    ]

    private static var coverCache: [String: NSImage] = [:]

    static func updateDockTile(folder: FolderGroupConfig, apps: [TrackedApp], totalBadge: String?) {
        let folderImage = renderFolderIcon(folder: folder, apps: Array(apps.prefix(4)))
        NSApp.applicationIconImage = folderImage
        NSApp.dockTile.badgeLabel = totalBadge
        NSApp.dockTile.display()
    }

    static func renderFolderIcon(folder: FolderGroupConfig, apps: [TrackedApp]) -> NSImage {
        let top4 = Array(apps.prefix(4))
        let appSig = top4.map { "\($0.bundleIdentifier):\($0.appPath):\($0.hasAnyUnread ? 1 : 0)" }.joined(separator: ",")
        let cacheKey = "\(folder.coverStyle.rawValue)|\(folder.glassTheme.rawValue)|\(folder.symbolName)|\(appSig)"
        if let cached = coverCache[cacheKey] {
            return cached
        }

        let canvasSize = NSSize(width: 512, height: 512)
        let image = NSImage(size: canvasSize)

        image.lockFocus()
        defer { image.unlockFocus() }

        guard let context = NSGraphicsContext.current?.cgContext else {
            return image
        }
        context.interpolationQuality = .high

        let palette = folder.glassTheme.gradientColors
        // Exact macOS Big Sur/Tahoe icon grid proportion (~80.5% plate inside 512px canvas)
        let plateRect = NSRect(x: 50, y: 50, width: 412, height: 412)
        let cornerRadius: CGFloat = 94
        let platePath = NSBezierPath(roundedRect: plateRect, xRadius: cornerRadius, yRadius: cornerRadius)

        context.saveGState()
        let shadow = NSShadow()
        shadow.shadowColor = NSColor.black.withAlphaComponent(0.28)
        shadow.shadowOffset = NSSize(width: 0, height: -10)
        shadow.shadowBlurRadius = 18
        shadow.set()

        let gradient = NSGradient(starting: palette.top, ending: palette.bottom)
        gradient?.draw(in: platePath, angle: -90)
        context.restoreGState()

        // Specular liquid glass top highlight
        context.saveGState()
        platePath.addClip()
        let sheenRect = NSRect(x: plateRect.minX, y: plateRect.midY, width: plateRect.width, height: plateRect.height * 0.52)
        let sheen = NSGradient(
            starting: NSColor.white.withAlphaComponent(folder.glassTheme == .frost ? 0.42 : 0.22),
            ending: NSColor.white.withAlphaComponent(0.0)
        )
        sheen?.draw(in: sheenRect, angle: -90)
        context.restoreGState()

        palette.border.setStroke()
        platePath.lineWidth = 4.5
        platePath.stroke()

        if folder.coverStyle == .symbol || top4.isEmpty {
            drawSymbolCover(
                symbolName: folder.symbolName.isEmpty ? "folder.fill" : folder.symbolName,
                color: palette.symbolColor,
                plateRect: plateRect
            )
            if coverCache.count > 64 { coverCache.removeAll() }
            coverCache[cacheKey] = image
            return image
        }

        let innerPadding: CGFloat = 46
        let spacing: CGFloat = 28
        let cellSize = (plateRect.width - innerPadding * 2 - spacing) / 2.0

        let positions: [NSPoint] = [
            NSPoint(x: plateRect.minX + innerPadding, y: plateRect.maxY - innerPadding - cellSize),
            NSPoint(x: plateRect.minX + innerPadding + cellSize + spacing, y: plateRect.maxY - innerPadding - cellSize),
            NSPoint(x: plateRect.minX + innerPadding, y: plateRect.minY + innerPadding),
            NSPoint(x: plateRect.minX + innerPadding + cellSize + spacing, y: plateRect.minY + innerPadding)
        ]

        for (index, app) in top4.enumerated() where index < 4 {
            let cellRect = NSRect(origin: positions[index], size: NSSize(width: cellSize, height: cellSize))
            let icon = AppCatalog.icon(forAppPath: app.appPath)

            context.saveGState()
            let clipPath = NSBezierPath(roundedRect: cellRect, xRadius: 34, yRadius: 34)
            clipPath.addClip()
            icon.draw(in: cellRect, from: .zero, operation: .sourceOver, fraction: 1.0)
            context.restoreGState()

            if app.hasAnyUnread {
                let dotDiameter: CGFloat = 48
                let dotRect = NSRect(
                    x: cellRect.maxX - dotDiameter * 0.72,
                    y: cellRect.maxY - dotDiameter * 0.72,
                    width: dotDiameter,
                    height: dotDiameter
                )
                let dotPath = NSBezierPath(ovalIn: dotRect)
                NSColor(calibratedRed: 1.0, green: 0.23, blue: 0.19, alpha: 1.0).setFill()
                dotPath.fill()

                NSColor.white.withAlphaComponent(0.95).setStroke()
                dotPath.lineWidth = 5.5
                dotPath.stroke()
            }
        }

        if coverCache.count > 64 { coverCache.removeAll() }
        coverCache[cacheKey] = image
        return image
    }

    private static func drawSymbolCover(symbolName: String, color: NSColor, plateRect: NSRect) {
        let config = NSImage.SymbolConfiguration(pointSize: 170, weight: .semibold)
            .applying(.init(paletteColors: [color]))
        guard let symbol = NSImage(systemSymbolName: symbolName, accessibilityDescription: nil)?
            .withSymbolConfiguration(config) else {
            return
        }
        let targetSize = symbol.size
        let drawRect = NSRect(
            x: plateRect.midX - targetSize.width / 2.0,
            y: plateRect.midY - targetSize.height / 2.0,
            width: targetSize.width,
            height: targetSize.height
        )
        symbol.draw(in: drawRect, from: .zero, operation: .sourceOver, fraction: 0.94)
    }
}
