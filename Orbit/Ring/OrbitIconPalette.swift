//
//  OrbitIconPalette.swift
//  Orbit
//
//  从应用图标提取代表色，用作玻璃卡片背景；算法来自 Hammerspoon BlurHUD 的 dominantColor。
//

import AppKit

@MainActor
enum OrbitIconPalette {
    /// 按应用 id 缓存代表色，换批时图标不变就不重算。
    private static var cache: [String: NSColor] = [:]

    private static let sampleSize = 32
    private static let bytesPerPixel = 4
    private static let bucketCount = 12
    private static let neutralTint = NSColor(calibratedWhite: 0.42, alpha: 1)

    /// 卡片底色来源：图标里权重最高的那族色相；取不到鲜艳像素时用图标自身的平均色。
    static func tint(for app: AppRecord) -> NSColor {
        if app.isEmptySlot { return neutralTint }
        if let cached = cache[app.id] { return cached }
        let color = highlight(from: app.icon) ?? neutralTint
        cache[app.id] = color
        return color
    }

    /// HSB 色相分桶投票。
    ///
    /// 直接做 RGB 加权平均会让 Chrome 这类多色图标的红绿蓝互补色互相抵消成米灰；
    /// 先按色相分十二桶、以 saturation×brightness 累加权重，再在最强桶内做加权平均。
    /// 小尺寸的 ICNS representation 有些 App 是灰度的（Postman 的 64px 版本），
    /// 所以必须先向系统要一份高分辨率的，再降采样到 32×32 采样。
    private static func highlight(from image: NSImage) -> NSColor? {
        var pixels = [UInt8](repeating: 0, count: sampleSize * sampleSize * bytesPerPixel)
        var imageRect = NSRect(x: 0, y: 0, width: 128, height: 128)
        guard let space = CGColorSpace(name: CGColorSpace.sRGB),
              let context = CGContext(
                data: &pixels,
                width: sampleSize,
                height: sampleSize,
                bitsPerComponent: 8,
                bytesPerRow: sampleSize * bytesPerPixel,
                space: space,
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
              ),
              let cgImage = image.cgImage(forProposedRect: &imageRect, context: nil, hints: nil) else {
            return nil
        }
        context.draw(cgImage, in: NSRect(x: 0, y: 0, width: sampleSize, height: sampleSize))

        /* 先严格只认鲜艳像素；再放宽到全图；都不中用图标平均色，避免退回白卡 */
        if let color = vote(pixels, inset: Int(Double(sampleSize) * 0.2), minSaturation: 0.30, minBrightness: 0.20) {
            return color
        }
        if let color = vote(pixels, inset: 0, minSaturation: 0.18, minBrightness: 0.10) {
            return color
        }
        return neutralColor(pixels)
    }

    /// 一轮色相投票：只采样 inset 之后的中心区域，返回权重最大桶内的加权 RGB 平均。
    private static func vote(
        _ pixels: [UInt8],
        inset: Int,
        minSaturation: Double,
        minBrightness: Double
    ) -> NSColor? {
        var weights = [Double](repeating: 0, count: bucketCount)
        var reds = [Double](repeating: 0, count: bucketCount)
        var greens = [Double](repeating: 0, count: bucketCount)
        var blues = [Double](repeating: 0, count: bucketCount)

        for y in inset ..< (sampleSize - inset) {
            for x in inset ..< (sampleSize - inset) {
                let offset = (y * sampleSize + x) * bytesPerPixel
                let r = Double(pixels[offset]) / 255
                let g = Double(pixels[offset + 1]) / 255
                let b = Double(pixels[offset + 2]) / 255
                let a = Double(pixels[offset + 3]) / 255
                guard a >= 0.5 else { continue }

                let maxC = max(r, g, b)
                let minC = min(r, g, b)
                let saturation = maxC > 0 ? (maxC - minC) / maxC : 0
                guard maxC >= minBrightness, saturation >= minSaturation else { continue }
                if maxC > 0.95, saturation < 0.15 { continue }

                /* 由 RGB 极差求色相，再归入 30 度一档的桶 */
                let delta = maxC - minC
                var hue = 0.0
                if delta > 0 {
                    if maxC == r {
                        hue = ((g - b) / delta).truncatingRemainder(dividingBy: 6)
                    } else if maxC == g {
                        hue = (b - r) / delta + 2
                    } else {
                        hue = (r - g) / delta + 4
                    }
                    hue *= 60
                    if hue < 0 { hue += 360 }
                }
                let bucket = min(Int(hue / (360 / Double(bucketCount))), bucketCount - 1)
                let weight = saturation * maxC
                weights[bucket] += weight
                reds[bucket] += r * weight
                greens[bucket] += g * weight
                blues[bucket] += b * weight
            }
        }

        guard let best = weights.indices.max(by: { weights[$0] < weights[$1] }), weights[best] > 0 else {
            return nil
        }
        return NSColor(
            red: CGFloat(reds[best] / weights[best]),
            green: CGFloat(greens[best] / weights[best]),
            blue: CGFloat(blues[best] / weights[best]),
            alpha: 1
        )
    }

    /// 中性图标（如 Cursor 的深灰）没有可投票的色相，用不透明像素的平均色兜底。
    private static func neutralColor(_ pixels: [UInt8]) -> NSColor? {
        var red = 0.0
        var green = 0.0
        var blue = 0.0
        var count = 0.0
        for offset in stride(from: 0, to: pixels.count, by: bytesPerPixel) {
            let alpha = Double(pixels[offset + 3]) / 255
            guard alpha >= 0.5 else { continue }
            red += Double(pixels[offset]) / 255
            green += Double(pixels[offset + 1]) / 255
            blue += Double(pixels[offset + 2]) / 255
            count += 1
        }
        guard count > 0 else { return nil }
        return NSColor(red: CGFloat(red / count), green: CGFloat(green / count), blue: CGFloat(blue / count), alpha: 1)
    }
}
