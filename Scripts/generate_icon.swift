#!/usr/bin/env swift
import Foundation
import AppKit
import CoreGraphics

guard CommandLine.arguments.count >= 2 else {
    fputs("Usage: generate_icon.swift <output.iconset>\n", stderr)
    exit(1)
}

let outputDir = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
try FileManager.default.createDirectory(at: outputDir, withIntermediateDirectories: true)

func roundedRectPath(_ rect: CGRect, radius: CGFloat) -> CGPath {
    // Smooth superellipse-like continuous rounded rect via NSBezierPath
    let path = NSBezierPath(roundedRect: rect, xRadius: radius, yRadius: radius)
    let cgPath = CGMutablePath()
    var points = [NSPoint](repeating: .zero, count: 3)
    for i in 0..<path.elementCount {
        switch path.element(at: i, associatedPoints: &points) {
        case .moveTo:
            cgPath.move(to: points[0])
        case .lineTo:
            cgPath.addLine(to: points[0])
        case .curveTo, .cubicCurveTo:
            cgPath.addCurve(to: points[2], control1: points[0], control2: points[1])
        case .quadraticCurveTo:
            cgPath.addQuadCurve(to: points[1], control: points[0])
        case .closePath:
            cgPath.closeSubpath()
        @unknown default:
            break
        }
    }
    return cgPath
}

func drawGlassPane(
    in ctx: CGContext,
    rect: CGRect,
    radius: CGFloat,
    tintTop: CGColor,
    tintBottom: CGColor,
    specularAlpha: CGFloat = 0.85
) {
    let cs = CGColorSpaceCreateDeviceRGB()
    let path = roundedRectPath(rect, radius: radius)

    // Soft ambient glass elevation shadow
    ctx.saveGState()
    ctx.setShadow(
        offset: CGSize(width: 0, height: -rect.height * 0.045),
        blur: rect.width * 0.10,
        color: CGColor(red: 0.01, green: 0.04, blue: 0.14, alpha: 0.42)
    )
    ctx.addPath(path)
    ctx.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 0.08))
    ctx.fillPath()
    ctx.restoreGState()

    // Translucent glass body gradient
    ctx.saveGState()
    ctx.addPath(path)
    ctx.clip()

    if let grad = CGGradient(
        colorsSpace: cs,
        colors: [tintTop, tintBottom] as CFArray,
        locations: [0.0, 1.0]
    ) {
        ctx.drawLinearGradient(
            grad,
            start: CGPoint(x: rect.minX, y: rect.maxY),
            end: CGPoint(x: rect.maxX, y: rect.minY),
            options: []
        )
    }

    // Diagonal optical sheen across the glass surface
    if let sheen = CGGradient(
        colorsSpace: cs,
        colors: [
            CGColor(red: 1, green: 1, blue: 1, alpha: 0.34),
            CGColor(red: 1, green: 1, blue: 1, alpha: 0.06),
            CGColor(red: 1, green: 1, blue: 1, alpha: 0.0)
        ] as CFArray,
        locations: [0.0, 0.45, 1.0]
    ) {
        ctx.drawLinearGradient(
            sheen,
            start: CGPoint(x: rect.minX, y: rect.maxY),
            end: CGPoint(x: rect.midX + rect.width * 0.25, y: rect.midY - rect.height * 0.2),
            options: []
        )
    }

    // Bottom internal cyan-white bounce light
    if let bounce = CGGradient(
        colorsSpace: cs,
        colors: [
            CGColor(red: 0.62, green: 0.90, blue: 1.0, alpha: 0.28),
            CGColor(red: 0.62, green: 0.90, blue: 1.0, alpha: 0.0)
        ] as CFArray,
        locations: [0.0, 1.0]
    ) {
        ctx.drawRadialGradient(
            bounce,
            startCenter: CGPoint(x: rect.maxX - rect.width * 0.22, y: rect.minY + rect.height * 0.12),
            startRadius: 0,
            endCenter: CGPoint(x: rect.maxX - rect.width * 0.22, y: rect.minY + rect.height * 0.12),
            endRadius: max(rect.width, rect.height) * 0.72,
            options: []
        )
    }
    ctx.restoreGState()

    // Specular rim highlight stroke (bright top-left, subtle bottom-right)
    ctx.saveGState()
    let strokeWidth = max(1.0, rect.width * 0.018)
    let insetRect = rect.insetBy(dx: strokeWidth * 0.5, dy: strokeWidth * 0.5)
    let strokePath = roundedRectPath(insetRect, radius: max(1, radius - strokeWidth * 0.5))
    ctx.addPath(strokePath)
    ctx.setLineWidth(strokeWidth)
    ctx.replacePathWithStrokedPath()
    ctx.clip()

    if let rim = CGGradient(
        colorsSpace: cs,
        colors: [
            CGColor(red: 1.0, green: 1.0, blue: 1.0, alpha: specularAlpha),
            CGColor(red: 0.72, green: 0.91, blue: 1.0, alpha: specularAlpha * 0.42),
            CGColor(red: 0.58, green: 0.76, blue: 1.0, alpha: specularAlpha * 0.18),
            CGColor(red: 1.0, green: 1.0, blue: 1.0, alpha: specularAlpha * 0.52)
        ] as CFArray,
        locations: [0.0, 0.35, 0.68, 1.0]
    ) {
        ctx.drawLinearGradient(
            rim,
            start: CGPoint(x: rect.minX, y: rect.maxY),
            end: CGPoint(x: rect.maxX, y: rect.minY),
            options: []
        )
    }
    ctx.restoreGState()
}

func renderIcon(pixelSize: Int) -> Data? {
    let s = CGFloat(pixelSize)
    let cs = CGColorSpaceCreateDeviceRGB()
    guard let ctx = CGContext(
        data: nil,
        width: pixelSize,
        height: pixelSize,
        bitsPerComponent: 8,
        bytesPerRow: 0,
        space: cs,
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
    ) else {
        return nil
    }

    ctx.interpolationQuality = .high
    ctx.setAllowsAntialiasing(true)
    ctx.setShouldAntialias(true)

    // macOS Big Sur / Sequoia / Tahoe standard squircle margin (~9.7% inset)
    let margin = s * 0.097
    let tileRect = CGRect(x: margin, y: margin, width: s - margin * 2, height: s - margin * 2)
    let tileRadius = tileRect.width * 0.225
    let tilePath = roundedRectPath(tileRect, radius: tileRadius)

    // Outer Dock drop shadow
    ctx.saveGState()
    ctx.setShadow(
        offset: CGSize(width: 0, height: -s * 0.018),
        blur: s * 0.032,
        color: CGColor(red: 0, green: 0, blue: 0, alpha: 0.32)
    )
    ctx.addPath(tilePath)
    ctx.setFillColor(CGColor(red: 0.05, green: 0.09, blue: 0.20, alpha: 1.0))
    ctx.fillPath()
    ctx.restoreGState()

    // Clipped interior of the app icon tile
    ctx.saveGState()
    ctx.addPath(tilePath)
    ctx.clip()

    // Base rich obsidian-sapphire-indigo Liquid Glass canvas
    if let bg = CGGradient(
        colorsSpace: cs,
        colors: [
            CGColor(red: 0.07, green: 0.16, blue: 0.36, alpha: 1.0),
            CGColor(red: 0.06, green: 0.11, blue: 0.26, alpha: 1.0),
            CGColor(red: 0.04, green: 0.06, blue: 0.15, alpha: 1.0)
        ] as CFArray,
        locations: [0.0, 0.52, 1.0]
    ) {
        ctx.drawLinearGradient(
            bg,
            start: CGPoint(x: tileRect.minX, y: tileRect.maxY),
            end: CGPoint(x: tileRect.maxX, y: tileRect.minY),
            options: []
        )
    }

    // Iridescent cyan/azure aurora orb (top-left behind glass)
    if let cyanOrb = CGGradient(
        colorsSpace: cs,
        colors: [
            CGColor(red: 0.20, green: 0.78, blue: 1.0, alpha: 0.78),
            CGColor(red: 0.14, green: 0.52, blue: 0.98, alpha: 0.32),
            CGColor(red: 0.10, green: 0.30, blue: 0.85, alpha: 0.0)
        ] as CFArray,
        locations: [0.0, 0.48, 1.0]
    ) {
        let c = CGPoint(x: tileRect.minX + tileRect.width * 0.26, y: tileRect.maxY - tileRect.height * 0.24)
        ctx.drawRadialGradient(cyanOrb, startCenter: c, startRadius: 0, endCenter: c, endRadius: tileRect.width * 0.62, options: [])
    }

    // Soft prism-violet / rose glow (bottom-right behind glass)
    if let violetOrb = CGGradient(
        colorsSpace: cs,
        colors: [
            CGColor(red: 0.56, green: 0.34, blue: 0.98, alpha: 0.72),
            CGColor(red: 0.34, green: 0.22, blue: 0.82, alpha: 0.26),
            CGColor(red: 0.15, green: 0.10, blue: 0.45, alpha: 0.0)
        ] as CFArray,
        locations: [0.0, 0.5, 1.0]
    ) {
        let c = CGPoint(x: tileRect.maxX - tileRect.width * 0.20, y: tileRect.minY + tileRect.height * 0.22)
        ctx.drawRadialGradient(violetOrb, startCenter: c, startRadius: 0, endCenter: c, endRadius: tileRect.width * 0.62, options: [])
    }

    // Minimalist Liquid Glass Bento Window Panes (signature WidgetPane silhouette)
    let pad = tileRect.width * 0.145
    let gap = tileRect.width * 0.068
    let innerW = tileRect.width - pad * 2
    let innerH = tileRect.height - pad * 2
    let leftW = (innerW - gap) * 0.49
    let rightW = innerW - gap - leftW
    let topRightH = (innerH - gap) * 0.47
    let botRightH = innerH - gap - topRightH

    let leftPane = CGRect(
        x: tileRect.minX + pad,
        y: tileRect.minY + pad,
        width: leftW,
        height: innerH
    )
    let topRightPane = CGRect(
        x: leftPane.maxX + gap,
        y: tileRect.minY + pad + botRightH + gap,
        width: rightW,
        height: topRightH
    )
    let botRightPane = CGRect(
        x: leftPane.maxX + gap,
        y: tileRect.minY + pad,
        width: rightW,
        height: botRightH
    )

    let paneRadius = tileRect.width * 0.095

    // 1. Tall Hero Glass Pane (left)
    drawGlassPane(
        in: ctx,
        rect: leftPane,
        radius: paneRadius,
        tintTop: CGColor(red: 1.0, green: 1.0, blue: 1.0, alpha: 0.36),
        tintBottom: CGColor(red: 0.72, green: 0.90, blue: 1.0, alpha: 0.14),
        specularAlpha: 0.92
    )

    // Subtle minimalist optical accent inside left pane (clean luminous bar pair)
    let barInset = leftPane.width * 0.20
    let barW = leftPane.width - barInset * 2
    let barH = max(1.5, leftPane.height * 0.055)
    let topBar = CGRect(
        x: leftPane.minX + barInset,
        y: leftPane.minY + leftPane.height * 0.22,
        width: barW * 0.78,
        height: barH
    )
    let botBar = CGRect(
        x: leftPane.minX + barInset,
        y: leftPane.minY + leftPane.height * 0.12,
        width: barW * 0.52,
        height: barH * 0.82
    )
    ctx.addPath(roundedRectPath(topBar, radius: barH * 0.5))
    ctx.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 0.58))
    ctx.fillPath()
    ctx.addPath(roundedRectPath(botBar, radius: barH * 0.45))
    ctx.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 0.32))
    ctx.fillPath()

    // Glowing droplet lens circle in upper half of left pane
    let lensD = leftPane.width * 0.42
    let lensRect = CGRect(
        x: leftPane.midX - lensD * 0.5,
        y: leftPane.maxY - leftPane.height * 0.40,
        width: lensD,
        height: lensD
    )
    if let lensGrad = CGGradient(
        colorsSpace: cs,
        colors: [
            CGColor(red: 1.0, green: 1.0, blue: 1.0, alpha: 0.72),
            CGColor(red: 0.52, green: 0.88, blue: 1.0, alpha: 0.30)
        ] as CFArray,
        locations: [0.0, 1.0]
    ) {
        ctx.saveGState()
        ctx.addEllipse(in: lensRect)
        ctx.clip()
        ctx.drawLinearGradient(
            lensGrad,
            start: CGPoint(x: lensRect.minX, y: lensRect.maxY),
            end: CGPoint(x: lensRect.maxX, y: lensRect.minY),
            options: []
        )
        ctx.restoreGState()
    }

    // 2. Top-Right Glass Pane
    drawGlassPane(
        in: ctx,
        rect: topRightPane,
        radius: paneRadius,
        tintTop: CGColor(red: 0.82, green: 0.94, blue: 1.0, alpha: 0.34),
        tintBottom: CGColor(red: 0.58, green: 0.78, blue: 1.0, alpha: 0.14),
        specularAlpha: 0.88
    )

    // Minimalist glowing ring arc in top-right pane
    let ringR = min(topRightPane.width, topRightPane.height) * 0.25
    let ringCenter = CGPoint(x: topRightPane.midX, y: topRightPane.midY)
    ctx.saveGState()
    ctx.setLineWidth(max(1.5, tileRect.width * 0.026))
    ctx.setLineCap(.round)
    ctx.setStrokeColor(CGColor(red: 1, green: 1, blue: 1, alpha: 0.22))
    ctx.addArc(center: ringCenter, radius: ringR, startAngle: 0, endAngle: .pi * 2, clockwise: false)
    ctx.strokePath()
    ctx.setStrokeColor(CGColor(red: 0.92, green: 0.98, blue: 1.0, alpha: 0.84))
    ctx.addArc(center: ringCenter, radius: ringR, startAngle: .pi * 0.5, endAngle: -.pi * 0.85, clockwise: true)
    ctx.strokePath()
    ctx.restoreGState()

    // 3. Bottom-Right Glass Pane
    drawGlassPane(
        in: ctx,
        rect: botRightPane,
        radius: paneRadius,
        tintTop: CGColor(red: 0.86, green: 0.82, blue: 1.0, alpha: 0.30),
        tintBottom: CGColor(red: 0.64, green: 0.56, blue: 1.0, alpha: 0.12),
        specularAlpha: 0.84
    )

    // Minimalist rising glass pulse bars in bottom-right pane
    let pulseHeights: [CGFloat] = [0.34, 0.58, 0.44, 0.72]
    let pulseAreaW = botRightPane.width * 0.56
    let pulseGap = pulseAreaW * 0.10
    let singleW = (pulseAreaW - pulseGap * 3) / 4.0
    let pulseStartX = botRightPane.midX - pulseAreaW * 0.5
    let pulseBaseY = botRightPane.minY + botRightPane.height * 0.24
    let maxBarH = botRightPane.height * 0.52
    for (idx, frac) in pulseHeights.enumerated() {
        let h = max(2.0, maxBarH * frac)
        let r = CGRect(
            x: pulseStartX + CGFloat(idx) * (singleW + pulseGap),
            y: pulseBaseY,
            width: singleW,
            height: h
        )
        ctx.addPath(roundedRectPath(r, radius: singleW * 0.5))
        ctx.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: idx == 3 ? 0.78 : 0.46))
        ctx.fillPath()
    }

    // Outer specular glass rim around the entire squircle icon
    ctx.restoreGState()
    ctx.saveGState()
    let outerRimWidth = max(1.0, s * 0.0085)
    let outerRimPath = roundedRectPath(tileRect.insetBy(dx: outerRimWidth * 0.5, dy: outerRimWidth * 0.5), radius: tileRadius - outerRimWidth * 0.5)
    ctx.addPath(outerRimPath)
    ctx.setLineWidth(outerRimWidth)
    ctx.replacePathWithStrokedPath()
    ctx.clip()
    if let outerRim = CGGradient(
        colorsSpace: cs,
        colors: [
            CGColor(red: 1.0, green: 1.0, blue: 1.0, alpha: 0.62),
            CGColor(red: 0.66, green: 0.88, blue: 1.0, alpha: 0.20),
            CGColor(red: 0.86, green: 0.80, blue: 1.0, alpha: 0.38)
        ] as CFArray,
        locations: [0.0, 0.55, 1.0]
    ) {
        ctx.drawLinearGradient(
            outerRim,
            start: CGPoint(x: tileRect.minX, y: tileRect.maxY),
            end: CGPoint(x: tileRect.maxX, y: tileRect.minY),
            options: []
        )
    }
    ctx.restoreGState()

    guard let cgImage = ctx.makeImage() else { return nil }
    let rep = NSBitmapImageRep(cgImage: cgImage)
    rep.size = NSSize(width: pixelSize, height: pixelSize)
    return rep.representation(using: .png, properties: [:])
}

let specs: [(name: String, pixels: Int)] = [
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

for spec in specs {
    guard let png = renderIcon(pixelSize: spec.pixels) else {
        fputs("Failed to render \(spec.name)\n", stderr)
        exit(1)
    }
    try png.write(to: outputDir.appendingPathComponent(spec.name))
}
print("Generated AppIcon.iconset (\(specs.count) PNG sizes) at \(outputDir.path)")
