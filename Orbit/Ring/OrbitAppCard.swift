//
//  OrbitAppCard.swift
//  Orbit
//
//  One app on the ring.
//

import AppKit
import SwiftUI

struct OrbitAppCard: View {
    let app: AppRecord
    let cardNumber: Int
    /// Render order is also the deck order: later cards sit in front of earlier
    /// cards, so the depth ramp follows the existing spread instead of changing
    /// which card wins an overlap.
    let depthIndex: Int
    let depthCount: Int
    /// Where the card sits on the ring, in radians (0 = 3 o'clock).
    let angle: Double
    let isSelected: Bool
    let isDragging: Bool
    let isVanishing: Bool
    let dragOffset: CGSize
    let onSelect: () -> Void
    let onDragChanged: (CGSize) -> Void
    let onDragEnded: () -> Void

    @Environment(\.colorScheme) private var colorScheme

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var scatterProgress = 0.0

    private var shortcutHint: String {
        var hints: [String] = []
        if OrbitPreferences.numericShortcutsEnabled, cardNumber <= 9 {
            hints.append(String(cardNumber))
        }
        if OrbitPreferences.letterShortcutsEnabled, let letter = app.letterShortcut,
           !CharmstoneConfig.ijklDirectionsEnabled || !"IJKL".contains(letter) {
            hints.append(String(letter).lowercased())
        }
        return hints.joined(separator: " · ")
    }

    /// 卡片底下那行字：平时是快捷键，选中之后换成应用名。
    ///
    /// 换而不是加：the shortcut is what you needed while you were still looking
    /// for this card, and it is the one thing you no longer need once you have
    /// found it. Swapping keeps the card the same height and the fan the same
    /// shape, so confirming what is selected costs no layout at all.
    private var caption: String? {
        if isSelected {
            return app.name
        }
        return shortcutHint.isEmpty ? nil : shortcutHint
    }

    var body: some View {
        if app.isEmptySlot {
            let size = OrbitPreferences.cardScale
            Color.clear
                .frame(width: size.dimension, height: size.height)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        } else {
            occupiedCard
        }
    }

    private var occupiedCard: some View {
        let size = OrbitPreferences.cardScale
        let dimension = size.dimension
        let cornerRadius = OrbitRadius.card(dimension)
        return VStack(spacing: 0) {
            Spacer(minLength: 0)

            Image(nsImage: app.icon)
                .resizable()
                .aspectRatio(contentMode: .fit)
                .frame(width: size.iconDimension, height: size.iconDimension)

            Spacer(minLength: 0)

            if let caption {
                Text(caption)
                    .font(.system(size: isSelected ? 11 : 12, weight: .medium, design: .rounded))
                    .foregroundStyle(isSelected ? OrbitPalette.accent(on: colorScheme) : OrbitPreferences.cardFinish.hintColor)
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .frame(maxWidth: dimension - 12)
            }
        }
        .padding(.top, dimension * 0.16)
        .padding(.bottom, dimension * 0.1)
        .frame(width: dimension, height: size.height)
        .background(cardBackground(cornerRadius: cornerRadius))
        /* 卡片形状与颜色高亮由 AppKit 玻璃层负责，SwiftUI 不再画描边、渐变与投影 */
        .offset(dragOffset)
        .opacity(isVanishing ? 0.35 : 1)
        // Particles are drawn in unrotated screen space, so aim them straight
        // at the ring center rather than at the card's own bottom edge.
        .cardScatter(progress: scatterProgress, towards: angle + .pi, fragments: !reduceMotion)
        .contentShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
        .onTapGesture(perform: onSelect)
        .gesture(
            DragGesture(minimumDistance: 8)
                .onChanged { value in onDragChanged(value.translation) }
                .onEnded { _ in onDragEnded() }
        )
        .onChange(of: isVanishing) { _, newValue in
            if newValue {
                // 减弱动态效果时只淡出，不碎开。
                withAnimation(
                    reduceMotion
                        ? .easeOut(duration: 0.2)
                        : .easeIn(duration: OrbitPreferences.dispersionDuration)
                ) {
                    scatterProgress = 1
                }
            } else {
                scatterProgress = 0
            }
        }
        // 正在消散的卡片不再接受悬停、点击和拖拽。
        .allowsHitTesting(!isVanishing)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(Text(app.name))
        .accessibilityHint(Text(isSelected ? "accessibility.selected" : "accessibility.select"))
        .accessibilityAddTraits(isSelected ? [.isSelected] : [])
    }

    private func cardBackground(cornerRadius: CGFloat) -> some View {
        Color.clear
    }


}

/// 卡片只在它自己的输入变了时才重画。
///
/// The callbacks are rebuilt on every pass of the ring and closures cannot be
/// compared, so without this every card body re-ran whenever anything on the
/// ring changed — including each pointer move of a drag that only one card
/// takes part in. The callbacks only ever act on `app`, which compares by
/// identity, and on its position, which `angle` and `cardNumber` stand for.
extension OrbitAppCard: Equatable {
    static func == (lhs: OrbitAppCard, rhs: OrbitAppCard) -> Bool {
        lhs.app == rhs.app
            && lhs.cardNumber == rhs.cardNumber
            && lhs.depthIndex == rhs.depthIndex
            && lhs.depthCount == rhs.depthCount
            && lhs.angle == rhs.angle
            && lhs.isSelected == rhs.isSelected
            && lhs.isDragging == rhs.isDragging
            && lhs.isVanishing == rhs.isVanishing
            && lhs.dragOffset == rhs.dragOffset
    }
}

/// 卡片按在牌堆里的远近分三档，每一档的透明度、大小和两层投影一起定。
private struct DepthTier {
    let opacity: Double
    let scale: CGFloat
    let contactShadowOpacity: Double
    let ambientShadowOpacity: Double
    let ambientShadowRadius: CGFloat
    let ambientShadowY: CGFloat

    static let back = DepthTier(
        opacity: 0.94, scale: 0.97,
        contactShadowOpacity: 0.06,
        ambientShadowOpacity: 0.07, ambientShadowRadius: 12, ambientShadowY: 5
    )
    static let middle = DepthTier(
        opacity: 0.97, scale: 0.985,
        contactShadowOpacity: 0.08,
        ambientShadowOpacity: 0.10, ambientShadowRadius: 14, ambientShadowY: 6
    )
    static let front = DepthTier(
        opacity: 1, scale: 1,
        contactShadowOpacity: 0.10,
        ambientShadowOpacity: 0.13, ambientShadowRadius: 16, ambientShadowY: 8
    )
}

/// 卡片材质的配色。环上的卡片和设置页的预览卡都从这里取，两边不会各改各的。
extension OrbitPreferences.CardFinish {
    /// 卡面。
    ///
    /// 拖起来的那张白卡片变象牙，是原本就有的手感提示；静止那张也从纯白退到近白。
    ///
    /// 纯白是没有余地的颜色。With the wash behind it pulled down, a card at 1.0
    /// becomes the brightest thing on the screen by a margin and the fan reads
    /// as a row of light boxes rather than as paper. Half a step down still
    /// reads as a white card and leaves the hub — the one thing that is
    /// supposed to be emitting — somewhere to be brighter than.
    func face(isLifted: Bool = false) -> AnyShapeStyle {
        switch self {
        case .white: AnyShapeStyle(isLifted ? OrbitPalette.ivory : OrbitPalette.paper)
        case .black: AnyShapeStyle(Color.black.opacity(0.86))
        case .system: AnyShapeStyle(.regularMaterial)
        }
    }

    /// 卡片底下那行快捷键提示的颜色。
    var hintColor: Color {
        switch self {
        case .white: .black.opacity(0.42)
        case .black: .white.opacity(0.55)
        case .system: .secondary
        }
    }

    /// 打在卡面上的光有多强 —— 白卡片本来就亮，再加光只会糊掉。
    ///
    /// 白面上几乎不加：它已经快到顶了，任何 `plusLighter` 都只是在推高总亮度，
    /// 换不来一点形体。The dark finish is where this actually models anything.
    var lightStrength: Double {
        switch self {
        case .white: 0.03
        case .black: 0.24
        case .system: 0.12
        }
    }
}
