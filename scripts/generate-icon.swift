#!/usr/bin/env swift
import Foundation
import CoreGraphics
import ImageIO
import UniformTypeIdentifiers

guard CommandLine.arguments.count >= 2 else {
    fputs("Usage: generate-icon.swift <output.icns>\n", stderr)
    exit(2)
}

let outputICNS = URL(fileURLWithPath: CommandLine.arguments[1])
let tempDir = FileManager.default.temporaryDirectory.appendingPathComponent("AIMIcon-\(UUID().uuidString).iconset")
try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
defer { try? FileManager.default.removeItem(at: tempDir) }

func renderIcon(pixels: Int) -> CGImage? {
    let size = CGFloat(pixels)
    let colorSpace = CGColorSpaceCreateDeviceRGB()
    guard let ctx = CGContext(
        data: nil,
        width: pixels,
        height: pixels,
        bitsPerComponent: 8,
        bytesPerRow: 0,
        space: colorSpace,
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
    ) else { return nil }

    ctx.setAllowsAntialiasing(true)
    ctx.setShouldAntialias(true)

    // macOS icon inset & continuous rounded rect
    let inset = size * 0.088
    let cardRect = CGRect(x: inset, y: inset, width: size - inset * 2, height: size - inset * 2)
    let cornerRadius = cardRect.width * 0.225
    let cardPath = CGPath(roundedRect: cardRect, cornerWidth: cornerRadius, cornerHeight: cornerRadius, transform: nil)

    // Soft drop shadow
    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: -size * 0.022), blur: size * 0.04, color: CGColor(red: 0, green: 0, blue: 0, alpha: 0.45))
    ctx.addPath(cardPath)
    ctx.setFillColor(CGColor(red: 0.07, green: 0.09, blue: 0.13, alpha: 1))
    ctx.fillPath()
    ctx.restoreGState()

    // Background obsidian gradient inside squircle
    ctx.saveGState()
    ctx.addPath(cardPath)
    ctx.clip()

    let bgColors = [
        CGColor(red: 0.11, green: 0.14, blue: 0.20, alpha: 1),
        CGColor(red: 0.055, green: 0.07, blue: 0.105, alpha: 1)
    ] as CFArray
    if let bgGradient = CGGradient(colorsSpace: colorSpace, colors: bgColors, locations: [0.0, 1.0]) {
        ctx.drawLinearGradient(
            bgGradient,
            start: CGPoint(x: size * 0.5, y: cardRect.maxY),
            end: CGPoint(x: size * 0.5, y: cardRect.minY),
            options: []
        )
    }

    // Subtle top ambient teal glow
    let glowColors = [
        CGColor(red: 0.16, green: 0.78, blue: 0.62, alpha: 0.20),
        CGColor(red: 0.16, green: 0.78, blue: 0.62, alpha: 0.0)
    ] as CFArray
    if let glow = CGGradient(colorsSpace: colorSpace, colors: glowColors, locations: [0.0, 1.0]) {
        ctx.drawRadialGradient(
            glow,
            startCenter: CGPoint(x: size * 0.5, y: size * 0.62),
            startRadius: 0,
            endCenter: CGPoint(x: size * 0.5, y: size * 0.52),
            endRadius: size * 0.42,
            options: []
        )
    }

    // Precision gauge geometry
    let center = CGPoint(x: size * 0.5, y: size * 0.48)
    let gaugeRadius = size * 0.275
    let strokeWidth = size * 0.068
    let startAngle = CGFloat.pi * 1.18   // ~212° (lower-left)
    let endAngle = -CGFloat.pi * 0.18    // ~-32° (lower-right)

    // Base track arc
    ctx.setLineCap(.round)
    ctx.setLineWidth(strokeWidth)
    ctx.setStrokeColor(CGColor(red: 1, green: 1, blue: 1, alpha: 0.11))
    ctx.addArc(center: center, radius: gaugeRadius, startAngle: startAngle, endAngle: endAngle, clockwise: true)
    ctx.strokePath()

    // Active emerald-cyan gauge arc (68% fill)
    let sweep = startAngle - endAngle
    let activeEnd = startAngle - sweep * 0.68
    ctx.saveGState()
    let arcPath = CGMutablePath()
    arcPath.addArc(center: center, radius: gaugeRadius, startAngle: startAngle, endAngle: activeEnd, clockwise: true)
    let strokedArc = arcPath.copy(strokingWithWidth: strokeWidth, lineCap: .round, lineJoin: .round, miterLimit: 10)
    ctx.addPath(strokedArc)
    ctx.clip()

    let gaugeColors = [
        CGColor(red: 0.14, green: 0.84, blue: 0.60, alpha: 1),
        CGColor(red: 0.22, green: 0.72, blue: 0.96, alpha: 1)
    ] as CFArray
    if let gaugeGrad = CGGradient(colorsSpace: colorSpace, colors: gaugeColors, locations: [0.0, 1.0]) {
        ctx.drawLinearGradient(
            gaugeGrad,
            start: CGPoint(x: center.x - gaugeRadius, y: center.y),
            end: CGPoint(x: center.x + gaugeRadius, y: center.y + gaugeRadius),
            options: []
        )
    }
    ctx.restoreGState()

    // Crisp pace tick mark at ~78% along the arc
    let paceAngle = startAngle - sweep * 0.78
    let innerTick = CGPoint(
        x: center.x + cos(paceAngle) * (gaugeRadius - strokeWidth * 0.72),
        y: center.y + sin(paceAngle) * (gaugeRadius - strokeWidth * 0.72)
    )
    let outerTick = CGPoint(
        x: center.x + cos(paceAngle) * (gaugeRadius + strokeWidth * 0.72),
        y: center.y + sin(paceAngle) * (gaugeRadius + strokeWidth * 0.72)
    )
    ctx.setStrokeColor(CGColor(red: 1, green: 1, blue: 1, alpha: 0.92))
    ctx.setLineWidth(max(1.5, size * 0.016))
    ctx.setLineCap(.round)
    ctx.move(to: innerTick)
    ctx.addLine(to: outerTick)
    ctx.strokePath()

    // Precision needle pointing to activeEnd
    let needleLen = gaugeRadius * 0.66
    let needleTip = CGPoint(
        x: center.x + cos(activeEnd) * needleLen,
        y: center.y + sin(activeEnd) * needleLen
    )
    ctx.setStrokeColor(CGColor(red: 0.94, green: 0.97, blue: 1.0, alpha: 0.96))
    ctx.setLineWidth(max(2.0, size * 0.03))
    ctx.setLineCap(.round)
    ctx.move(to: center)
    ctx.addLine(to: needleTip)
    ctx.strokePath()

    // Pivot hub
    let hubRadius = size * 0.052
    ctx.setFillColor(CGColor(red: 0.94, green: 0.97, blue: 1.0, alpha: 1))
    ctx.fillEllipse(in: CGRect(x: center.x - hubRadius, y: center.y - hubRadius, width: hubRadius * 2, height: hubRadius * 2))
    let coreRadius = size * 0.022
    ctx.setFillColor(CGColor(red: 0.07, green: 0.09, blue: 0.13, alpha: 1))
    ctx.fillEllipse(in: CGRect(x: center.x - coreRadius, y: center.y - coreRadius, width: coreRadius * 2, height: coreRadius * 2))

    ctx.restoreGState()

    // Subtle specular hairline border
    ctx.addPath(cardPath)
    ctx.setStrokeColor(CGColor(red: 1, green: 1, blue: 1, alpha: 0.14))
    ctx.setLineWidth(max(1, size * 0.004))
    ctx.strokePath()

    return ctx.makeImage()
}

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

for (filename, px) in specs {
    guard let image = renderIcon(pixels: px) else {
        fputs("Failed to render \(filename)\n", stderr)
        exit(1)
    }
    let dest = tempDir.appendingPathComponent(filename)
    guard let writer = CGImageDestinationCreateWithURL(dest as CFURL, UTType.png.identifier as CFString, 1, nil) else {
        fputs("Failed to create PNG destination for \(filename)\n", stderr)
        exit(1)
    }
    CGImageDestinationAddImage(writer, image, nil)
    guard CGImageDestinationFinalize(writer) else {
        fputs("Failed to write \(filename)\n", stderr)
        exit(1)
    }
}

try FileManager.default.createDirectory(at: outputICNS.deletingLastPathComponent(), withIntermediateDirectories: true)
let iconutil = Process()
iconutil.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
iconutil.arguments = ["-c", "icns", tempDir.path, "-o", outputICNS.path]
try iconutil.run()
iconutil.waitUntilExit()
guard iconutil.terminationStatus == 0 else {
    fputs("iconutil failed with status \(iconutil.terminationStatus)\n", stderr)
    exit(1)
}
print("Generated \(outputICNS.path)")
