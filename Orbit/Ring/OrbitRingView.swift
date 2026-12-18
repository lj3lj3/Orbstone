//
//  OrbitRingView.swift
//  Orbit
//
//  The ring itself: backdrop, trail, cards and hub, laid out by the model.
//

import AppKit
import SwiftUI

struct OrbitRingView: View {
    let model: OrbitRingViewModel

    @State private var hasAppeared = false

    var body: some View {
        layout
            .frame(width: model.panelSize.width, height: model.panelSize.height)
            .onAppear { hasAppeared = true }
    }

    /// 1 表示扇面已经完全展开，0 表示所有卡片都还叠在中心。
    ///
    /// The whole panel used to arrive as one 0.9→1 scale, which is the motion a
    /// dialog makes: it says "a thing appeared", not "these came from
    /// somewhere". Deploying each card outward from the hub instead makes the
    /// ring's own geometry the animation — the cards travel the radius they
    /// live on — and gives the dismissal a path to mirror.
    private var deployProgress: Double {
        model.isDeployed(hasAppeared: hasAppeared) ? 1 : 0
    }

    /// 每张卡片错开一点起飞，扇面就是"甩"开的而不是"张"开的。
    ///
    /// Only on the way out. Staggering the collapse as well would leave the last
    /// card still travelling after the window is due to go, and a cancel has to
    /// feel immediate.
    private func deployDelay(for index: Int) -> Double {
        guard !model.opensInstantly, !model.isCollapsing else { return 0 }
        /* 换批收起时把错开顺序倒过来，消失正好是出现的反向 */
        let order = model.isRingFolding ? model.apps.count - 1 - index : index
        let count = model.apps.count
        return model.isRingSwapping
            ? OrbitPreferences.ringSwapDelay(forCard: order, of: count)
            : OrbitPreferences.deployDelay(forCard: order, of: count)
    }

    /// 换批期间用更短的曲线，让收起与展开紧跟彼此、不留空环。
    private func cardAnimation(for index: Int) -> Animation? {
        guard !model.opensInstantly, !model.isCollapsing else { return nil }
        let delay = deployDelay(for: index)
        return model.isRingSwapping
            ? .easeInOut(duration: OrbitPreferences.ringSwapCardDuration).delay(delay)
            : OrbitPreferences.deployCardSpring.delay(delay)
    }

    /// Two equal halves rather than an HStack sized by its contents. The ring
    /// canvas and the preview are very different widths, and letting either one
    /// absorb the leftover space is what pulled the pair off the screen's
    /// centre line; giving each the same half puts them on opposite ends of it.
    @ViewBuilder
    private var layout: some View {
        if model.showsPreview {
            HStack(spacing: 0) {
                ringCanvas
                    .frame(width: model.columnWidth)

                OrbitPreviewPanel(model: model)
                    .frame(width: model.columnWidth)
                    .opacity(deployProgress)
                    .animation(
                        model.deployAnimation(
                            OrbitPreferences.deployPanelFade
                                .delay(model.isCollapsing ? 0 : OrbitPreferences.deployPanelDelay)
                        ),
                        value: deployProgress
                    )
            }
        } else {
            ringCanvas
        }
    }

    private var ringCanvas: some View {
        let hub = CGPoint(x: model.canvasSize / 2, y: model.canvasSize / 2)

        return ZStack {
            /* 只展示固定配置的卡片组成圆环，不再画大背景与内侧槽位 */
            ForEach(Array(model.apps.enumerated()), id: \.element.id) { index, app in
                let basePosition = model.position(for: index)
                OrbitAppCard(
                    app: app,
                    cardNumber: index + 1,
                    depthIndex: index,
                    depthCount: model.apps.count,
                    angle: model.angle(for: index),
                    isSelected: model.selectedID == app.id,
                    isDragging: model.draggedAppID == app.id,
                    isVanishing: model.departingAppIDs.contains(app.id),
                    dragOffset: model.draggedAppID == app.id ? model.dragOffset : .zero,
                    onSelect: { model.select(app) },
                    onDragChanged: { offset in
                        if model.draggedAppID != app.id {
                            model.beginAppDrag(app)
                        }
                        let draggedCenter = CGPoint(
                            x: basePosition.x + offset.width,
                            y: basePosition.y + offset.height
                        )
                        let distance = hypot(draggedCenter.x - hub.x, draggedCenter.y - hub.y)
                        model.updateAppDrag(
                            app,
                            offset: offset,
                            overCenter: distance <= OrbitPreferences.centerQuitReach
                        )
                    },
                    onDragEnded: { model.finishAppDrag(app) }
                )
                .equatable()
                // 卡片是从中心甩出去的，收的时候原路收回去。
                .position(basePosition)
                .opacity(deployProgress)
                .animation(cardAnimation(for: index), value: deployProgress)
                // A lifted card must never slide underneath its neighbours.
                .zIndex(model.draggedAppID == app.id ? 2 : (model.selectedID == app.id ? 1 : 0))
            }

            OrbitCenterControl(
                mode: model.centerMode,
                selectionToken: model.selectedID,
                isFileTargeted: Binding(
                    get: { model.fileDropPhase.acceptsHover },
                    set: { model.setFileDragTargeted($0) }
                ),
                onCancel: { model.cancel() },
                onConfirm: { model.confirmFromHub() },
                onDrop: { providers in model.handleFileDrop(providers) }
            )
            .position(hub)
            // 星芯先亮起来，卡片才从它里面飞出去 —— 光源不能比被照亮的东西晚到。
            .opacity(deployProgress)
            .animation(
                model.deployAnimation(OrbitPreferences.deployHubSpring),
                value: deployProgress
            )
            .zIndex(3)
        }
        .frame(width: model.canvasSize, height: model.canvasSize)
        .background(Color.clear)
        // 画布按扇面的重心回正，而不是按它自己的几何中心。
        .offset(model.fanRecentring)
        .animation(.spring(response: 0.26, dampingFraction: 0.8), value: model.selectedID)
        .animation(.spring(response: 0.26, dampingFraction: 0.8), value: model.centerMode)
    }

}
