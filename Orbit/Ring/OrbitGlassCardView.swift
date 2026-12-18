//
//  OrbitGlassCardView.swift
//  Orbit
//
//  单张玻璃卡片；环形界面与设置页外观预览共用，预览才不会和实际效果脱节。
//

import AppKit
import SwiftUI

/// 一张卡片的 AppKit 承载视图：底色渐变、顶部柔光、透明玻璃与选中边缘描边。
final class OrbitGlassCardView: NSView {
    private let edge = CAShapeLayer()
    private let isSelectable: Bool

    init(frame: NSRect, tint: NSColor, accent: NSColor, isSelectable: Bool = true) {
        self.isSelectable = isSelectable
        super.init(frame: frame)
        wantsLayer = true
        let corner = OrbitRadius.card(frame.width)

        let glass = NSGlassEffectView(frame: bounds)
        glass.wantsLayer = true
        glass.style = .clear
        glass.cornerRadius = corner
        addSubview(glass)

        // 渐变叠在玻璃表面，避免材质折射把透明边界变成亮线。
        let backdrop = Self.makeBackdrop(frame: bounds, radius: corner, tint: tint)
        backdrop.zPosition = 1
        layer?.addSublayer(backdrop)

        let highlight = Self.makeHighlight(frame: bounds, radius: corner)
        highlight.zPosition = 2
        layer?.addSublayer(highlight)

        edge.frame = bounds
        edge.path = CGPath(
            roundedRect: bounds.insetBy(dx: 1.25, dy: 1.25),
            cornerWidth: corner - 1,
            cornerHeight: corner - 1,
            transform: nil
        )
        edge.fillColor = nil
        edge.strokeColor = accent.withAlphaComponent(0.95).cgColor
        edge.lineWidth = 2.5
        /* 玻璃的 BackingLayer 会被 AppKit 排到最前，靠 zPosition 把描边压在它上面 */
        edge.zPosition = 10
        edge.isHidden = true
        layer?.addSublayer(edge)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("OrbitGlassCardView 不支持从 nib 初始化")
    }

    /// 选中只亮边缘描边。
    func setSelected(_ selected: Bool) {
        edge.isHidden = !(isSelectable && selected)
    }

    /// 强调色变化时只换描边颜色，卡片其它部分不动。
    func setAccent(_ accent: NSColor) {
        edge.strokeColor = accent.withAlphaComponent(0.95).cgColor
    }

    /// 把环上倾角钉在 presentation layer 上。
    ///
    /// AppKit 会在下一次几何同步把 layer.transform 改回 identity，直接赋值看不到角度；
    /// frameCenterRotation 又会驱动布局引擎并撞上 NSGlassEffectView 的 NaN 断言。
    /// 常驻的 forwards 动画只作用于 CALayer 呈现值，不参与 AppKit 布局，两者都避开。
    func pinAngle(_ radians: Double) {
        let halfWidth = bounds.width / 2
        let halfHeight = bounds.height / 2
        let rotation = CGAffineTransform(translationX: halfWidth, y: halfHeight)
            .rotated(by: radians)
            .translatedBy(x: -halfWidth, y: -halfHeight)
        let transform = CATransform3DMakeAffineTransform(rotation)
        let animation = CABasicAnimation(keyPath: "transform")
        animation.fromValue = NSValue(caTransform3D: transform)
        animation.toValue = NSValue(caTransform3D: transform)
        animation.duration = 0.001
        animation.fillMode = .forwards
        animation.isRemovedOnCompletion = false
        layer?.add(animation, forKey: "orbitRingAngle")
    }

    /// 颜色从靠圆心的内缘向外淡开，到卡片外缘才完全透明。
    private static func makeBackdrop(frame: NSRect, radius: CGFloat, tint: NSColor) -> CAGradientLayer {
        let backdrop = CAGradientLayer()
        backdrop.frame = frame
        backdrop.cornerRadius = radius
        backdrop.masksToBounds = true
        var hue: CGFloat = 0
        var saturation: CGFloat = 0
        var brightness: CGFloat = 0
        var alpha: CGFloat = 0
        tint.usingColorSpace(.sRGB)?.getHue(&hue, saturation: &saturation, brightness: &brightness, alpha: &alpha)
        /* 取值来自设置页的微调滑块，读取处已在 CharmstoneConfig 夹紧 */
        let cappedBrightness = min(
            max(brightness * CGFloat(CharmstoneConfig.cardTintBrightness), 0.36),
            CGFloat(CharmstoneConfig.cardTintBrightnessCap)
        )
        /* 卡片材质不能只改面板外观：纯白提亮、纯黑压暗渐变底色，切换才有可见差别 */
        let finish = OrbitPreferences.cardFinish
        let finishBias: CGFloat = finish == .white ? 1.28 : (finish == .black ? 0.70 : 1.0)
        let base = NSColor(
            hue: hue,
            saturation: min(saturation * CGFloat(CharmstoneConfig.cardTintSaturation), CGFloat(CharmstoneConfig.cardTintSaturationCap)),
            brightness: min(max(cappedBrightness * finishBias, 0.18), 0.95),
            alpha: 1
        )
        let inner = base.blended(withFraction: CGFloat(CharmstoneConfig.cardInnerWhiteBlend), of: .white) ?? base
        backdrop.colors = [
            inner.withAlphaComponent(CGFloat(CharmstoneConfig.cardInnerAlpha)).cgColor,
            base.withAlphaComponent(CGFloat(CharmstoneConfig.cardMidAlpha)).cgColor,
            base.withAlphaComponent(0).cgColor,
        ]
        let midpoint = min(CharmstoneConfig.cardGradientMidpoint, CharmstoneConfig.cardGradientEnd)
        backdrop.locations = [0, NSNumber(value: midpoint), NSNumber(value: CharmstoneConfig.cardGradientEnd)]
        backdrop.startPoint = CGPoint(x: 0.5, y: 0)
        backdrop.endPoint = CGPoint(x: 0.5, y: 1)
        return backdrop
    }

    /// 内缘的柔光也朝外淡开。
    private static func makeHighlight(frame: NSRect, radius: CGFloat) -> CAGradientLayer {
        let highlight = CAGradientLayer()
        highlight.frame = frame
        highlight.cornerRadius = radius
        highlight.masksToBounds = true
        highlight.colors = [
            NSColor.white.withAlphaComponent(CGFloat(CharmstoneConfig.cardHighlightAlpha)).cgColor,
            NSColor.white.withAlphaComponent(0).cgColor,
        ]
        highlight.locations = [0, NSNumber(value: CharmstoneConfig.cardHighlightEnd)]
        highlight.startPoint = CGPoint(x: 0.5, y: 0)
        highlight.endPoint = CGPoint(x: 0.5, y: 1)
        return highlight
    }
}
