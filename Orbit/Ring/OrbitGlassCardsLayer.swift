//
//  OrbitGlassCardsLayer.swift
//  Orbit
//
//  AppKit 层的每卡玻璃，避免玻璃内部 SwiftUI 布局引擎参与 SwiftUI 树布局。
//

import AppKit
import SwiftUI

/// 按圆环几何摆放的玻璃卡片层，位于 SwiftUI 图标层之下。
final class OrbitGlassCardsLayer: NSView {
    private var selectionToken: NSObjectProtocol?
    /// 玻璃按槽位索引排列，空槽也使用同一套材质和动画。
    private var cards: [OrbitGlassCardView] = []

    init(model: OrbitRingViewModel, size: CGSize) {
        super.init(frame: NSRect(origin: .zero, size: size))
        wantsLayer = true
        let card = OrbitPreferences.cardScale
        let radius = model.ringRadius
        let hub = CGPoint(x: size.width / 2, y: size.height / 2)
        for (index, app) in model.apps.enumerated() {
            let angle = model.angle(for: index)
            let center = CGPoint(
                x: hub.x + cos(angle) * radius,
                y: hub.y + sin(angle) * radius
            )
            let frame = NSRect(
                x: center.x - card.dimension / 2,
                y: size.height - center.y - card.height / 2,
                width: card.dimension,
                height: card.height
            )
            let tint = OrbitIconPalette.tint(for: app)
            let cardView = OrbitGlassCardView(
                frame: frame,
                tint: tint,
                accent: NSColor(OrbitPalette.burgundy),
                isSelectable: !app.isEmptySlot
            )
            cardView.pinAngle(-(angle + .pi / 2) * OrbitPreferences.cardRotationFollow)
            addSubview(cardView)
            cards.append(cardView)
        }
        selectionToken = NotificationCenter.default.addObserver(
            forName: .orbitSelectionChanged,
            object: nil,
            queue: .main
        ) { [weak self] note in
            let index = note.userInfo?["index"] as? Int ?? -1
            self?.updateSelection(index >= 0 ? index : nil)
        }
        /* 换批时新建的玻璃层要直接带上当前高亮，不能等下一次选中通知 */
        let selected = model.selectedID.flatMap { id in model.apps.firstIndex(where: { $0.id == id }) }
        updateSelection(selected)
    }

    deinit {
        if let selectionToken {
            NotificationCenter.default.removeObserver(selectionToken)
        }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("OrbitGlassCardsLayer 不支持从 nib 初始化")
    }

    /// 换批用的紧凑节奏，常规唤出用的展开节奏。
    private enum StaggerStyle {
        case deploy
        case ringSwap
    }

    /// 初次唤出：与 SwiftUI 图标层共用同一套时长与错开，卡片和图标一起逐张出现。
    func playDeploy() {
        playStagger(fadingIn: true, style: .deploy)
    }

    /// 新一批玻璃卡片逐张淡入，节奏与 SwiftUI 图标层的展开一致。
    func playEntry() {
        playStagger(fadingIn: true, style: .ringSwap)
    }

    /// 旧一批玻璃卡片逐张淡出，顺序是展开的倒序。
    func playExit() {
        playStagger(fadingIn: false, style: .ringSwap)
    }

    /// 同一套错开顺序与时长同时驱动玻璃层和图标层，两层才能合成一个动画。
    private func playStagger(fadingIn: Bool, style: StaggerStyle) {
        let count = cards.count
        let duration = style == .deploy
            ? OrbitPreferences.deployCardResponse
            : OrbitPreferences.ringSwapCardDuration
        for (index, view) in cards.enumerated() {
            if fadingIn { view.alphaValue = 0 }
            let order = fadingIn ? index : count - 1 - index
            let delay = style == .deploy
                ? OrbitPreferences.deployDelay(forCard: order, of: count)
                : OrbitPreferences.ringSwapDelay(forCard: order, of: count)
            DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak view] in
                NSAnimationContext.runAnimationGroup { context in
                    context.duration = duration
                    context.timingFunction = CAMediaTimingFunction(name: fadingIn ? .easeOut : .easeIn)
                    view?.animator().alphaValue = fadingIn ? 1 : 0
                }
            }
        }
    }

    /// 选中只亮边缘描边，卡片底色与玻璃 tint 完全不变。
    private func updateSelection(_ selected: Int?) {
        for index in cards.indices {
            cards[index].setSelected(index == selected)
        }
    }
}
