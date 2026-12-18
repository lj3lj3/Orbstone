//
//  OrbitWindowController.swift
//  Orbit
//

import AppKit
import OSLog
import SwiftUI

private let activationLogger = Logger(
    subsystem: Bundle.main.bundleIdentifier ?? "app.orbstone.local",
    category: "AppActivation"
)

private let ringSwitchLogger = Logger(
    subsystem: Bundle.main.bundleIdentifier ?? "app.orbstone.local",
    category: "RingSwitch"
)

private let keyboardLogger = Logger(
    subsystem: Bundle.main.bundleIdentifier ?? "app.orbstone.local",
    category: "KeyboardCommand"
)

private final class OrbitPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }
}

@MainActor
final class OrbitWindowController: NSObject {
    static let shared = OrbitWindowController()

    private var panel: OrbitPanel?
    /// 铺满屏幕的暗场，永远排在环下面一层。
    private var scrim: NSPanel?
    private var model: OrbitRingViewModel?
    private var pointerGeometry: (hub: CGPoint, screenFrame: CGRect?)?
    private var trackpadOwnsPanel = false
    private var pointerMonitors: [Any] = []
    private var notificationTokens: [NSObjectProtocol] = []
    /// Esc 兜底监听：本地的管环窗口收到的键，全局的管落到别的 App 的键。
    private var escapeMonitors: [Any] = []

    /// 哪一次收场还算数。
    ///
    /// Cancelling now folds the cards back into the hub before the window goes,
    /// so teardown is deferred by the length of that animation. Re-summoning
    /// inside that window has to invalidate the pending teardown, or it would
    /// close the ring the user has just opened.
    private var dismissGeneration = 0

    private override init() {
        super.init()

        notificationTokens.append(
            NotificationCenter.default.addObserver(
                forName: .orbitTriggerReleased,
                object: nil,
                queue: .main
            ) { [weak self] _ in
                MainActor.assumeIsolated {
                    self?.confirmTriggerRelease()
                }
            }
        )

        notificationTokens.append(
            NotificationCenter.default.addObserver(
                forName: .orbitKeyboardCommand,
                object: nil,
                queue: .main
            ) { [weak self] notification in
                let rawCommand = notification.userInfo?["command"] as? String
                let value = notification.userInfo?["value"] as? String
                MainActor.assumeIsolated {
                    self?.handleKeyboardCommand(rawCommand: rawCommand, value: value)
                }
            }
        )

        let monitors: [Any?] = [
            NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
                guard event.keyCode == 53, self?.panel != nil else { return event }
                self?.dismissImmediately()
                return nil
            },
            NSEvent.addGlobalMonitorForEvents(matching: .keyDown) { [weak self] event in
                guard event.keyCode == 53, self?.panel != nil else { return }
                self?.dismissImmediately()
            },
        ]
        escapeMonitors = monitors.compactMap { $0 }

        notificationTokens.append(
            NotificationCenter.default.addObserver(
                forName: .orbitRingChanged,
                object: nil,
                queue: .main
            ) { [weak self] notification in
                let rawRing = notification.userInfo?["ring"] as? String
                let index = notification.userInfo?["index"] as? Int
                let source = notification.object as? OrbitRingViewModel
                Task { @MainActor [weak self] in
                    guard let self, let source, self.model === source,
                          let rawRing, let ring = CharmstoneRing(rawValue: rawRing), let index else { return }
                    self.playRingSwitch(to: ring, selecting: index)
                }
            }
        )
    }

    /// 换批动画的代号，窗口或模型已经不是这一次时后续步骤就地作废。
    private var ringSwitchGeneration = 0

    /// 近远环切换：旧一批卡片收起，换一批新卡片逐张展开，而不是原地换图标。
    private func playRingSwitch(to ring: CharmstoneRing, selecting index: Int) {
        guard let model, let container = panel?.contentView else { return }
        ringSwitchGeneration += 1
        let generation = ringSwitchGeneration
        /* SwiftUI 卡片层一直留着，靠模型里原有的 deployProgress 收起再展开 */
        let outgoingGlass = container.subviews.first { $0 is OrbitGlassCardsLayer }
        let hosting = container.subviews.first { $0 is NSHostingView<OrbitRingView> }
        ringSwitchLogger.notice(
            "ring batch switch begin ring=\(ring.rawValue, privacy: .public) slot=\(index, privacy: .public) generation=\(generation, privacy: .public)"
        )
        /* 旧一批逐张倒序淡出；SwiftUI 图标层同时由 deployProgress 收起 */
        (outgoingGlass as? OrbitGlassCardsLayer)?.playExit()
        DispatchQueue.main.asyncAfter(deadline: .now() + OrbitPreferences.ringSwapPhase) { [weak self] in
            guard let self,
                  self.ringSwitchGeneration == generation,
                  self.model === model,
                  self.panel?.contentView === container else {
                model.cancelRingSwitch()
                return
            }
            outgoingGlass?.removeFromSuperview()
            hosting?.alphaValue = 1
            model.applyRingSwitch(to: ring, selecting: index)
            let glass = OrbitGlassCardsLayer(model: model, size: container.bounds.size)
            if let hosting {
                container.addSubview(glass, positioned: .below, relativeTo: hosting)
            } else {
                container.addSubview(glass)
            }
            glass.playEntry()
            ringSwitchLogger.notice(
                "ring batch deployed ring=\(ring.rawValue, privacy: .public) slot=\(index, privacy: .public) cards=\(model.apps.count, privacy: .public)"
            )
            /* 展开落定才解除方向键等待，整段换批算一次动作 */
            DispatchQueue.main.asyncAfter(
                deadline: .now() + OrbitPreferences.ringSwapSettle - OrbitPreferences.ringSwapPhase
            ) { [weak self] in
                guard let self, self.ringSwitchGeneration == generation, self.model === model else { return }
                model.finishRingSwitch()
            }
        }
    }

    func show(
        at location: CGPoint,
        fromTrackpad: Bool = false,
        initialDirection: CharmstoneArrow? = nil
    ) {
        // Tear down any stale panel without reporting a close: the ring is
        // being opened right now, and telling the hotkey service otherwise
        // would switch key handling straight back off.
        tearDownPanel()

        /* 固定槽位启动器不需要窗口服务查询，唤出只做一次轻量取前应用 */
        let currentWindow: CurrentWindow? = nil
        let recentCurrentAppWindowIDs: [CGWindowID] = []
        let preferredCurrentAppWindow: WindowTarget? = nil

        /* 固定配置的八张卡片，不展示最近使用的应用 */
        let apps = CharmstoneConfig.fixedApps(ring: .near)

        // 一次唤出只挑一次屏幕，尺寸和摆放共用它。以前尺寸问 `NSScreen.main`、
        // 摆放问光标所在屏，双屏时两者根本不是同一块。
        let targetScreen = screen(containing: location)

        // 方向键唤出使用该方向。单独按住组合键时按设置决定是否预选。
        let preselecting = initialDirection == nil && OrbitPreferences.ringOpeningBehavior == .quickSwitch
            ? OrbitRingViewModel.entryCardID(in: apps)
            : nil

        let ringModel = OrbitRingViewModel(
            apps: apps,
            showsPreview: false,
            screen: targetScreen,
            preselecting: preselecting,
            currentWindow: currentWindow,
            recentCurrentAppWindowIDs: recentCurrentAppWindowIDs,
            preferredCurrentAppWindow: preferredCurrentAppWindow
        )

        ringModel.onCancel = { [weak self] in
            self?.dismissCancelled()
        }
        ringModel.onActivate = { [weak self] app in
            self?.activate(app)
        }

        model = ringModel
        if let initialDirection {
            handleKeyboardCommand(rawCommand: OrbitKeyboardCommand.direction.rawValue, value: initialDirection.rawValue)
        }
        let ringPanel = makePanel(
            at: anchor(for: location, on: targetScreen),
            model: ringModel,
            on: targetScreen
        )
        panel = ringPanel
        let hub = ringModel.hubCenterInPanel
        // 圆心从面板左上算，鼠标坐标从屏幕左下算。
        let screenHub = CGPoint(x: ringPanel.frame.minX + hub.x, y: ringPanel.frame.maxY - hub.y)
        pointerGeometry = (screenHub, targetScreen?.frame)
        trackpadOwnsPanel = fromTrackpad
        if fromTrackpad {
            ringModel.trackpadMoved(displacement: CGPoint(x: location.x - screenHub.x, y: location.y - screenHub.y))
        }
        startPointerMonitoring()

        ringPanel.orderFrontRegardless()
        ringPanel.makeKey()
    }

    func handleTrackpadAction(_ action: RestToOneRecognizer.Action, cursor: CGPoint) {
        switch action {
        case .summon:
            TriggerMonitor.shared.gestureDidSummon()
            show(at: cursor, fromTrackpad: true)
        case .move, .release, .cancel:
            guard trackpadOwnsPanel, let model else { return }
            if action != .cancel { updatePointer(cursor, trackpad: true) }
            guard action != .move else { return }
            trackpadOwnsPanel = false
            if action == .release {
                model.trackpadReleased()
            } else {
                model.cancel()
            }
        }
    }

    private func startPointerMonitoring() {
        guard CharmstoneConfig.hoverEnabled else { return }
        let move: (NSEvent) -> Void = { [weak self] event in
            // 窗口出现时也可能收到零位移的 mouseMoved。
            guard event.deltaX != 0 || event.deltaY != 0 else { return }
            self?.updatePointer(NSEvent.mouseLocation)
        }
        pointerMonitors = [
            NSEvent.addLocalMonitorForEvents(matching: .mouseMoved) { event in
                move(event)
                return event
            },
            NSEvent.addGlobalMonitorForEvents(matching: .mouseMoved, handler: move),
        ].compactMap { $0 }
    }

    private func updatePointer(_ cursor: CGPoint, trackpad: Bool = false) {
        guard let geometry = pointerGeometry, let model else { return }
        if let screen = geometry.screenFrame, !NSMouseInRect(cursor, screen, false) { return }
        let displacement = CGPoint(x: cursor.x - geometry.hub.x, y: cursor.y - geometry.hub.y)
        if CharmstoneConfig.hoverEnabled {
            model.selectFromPointer(at: cursor, displacement: displacement)
        }
        if trackpad { model.trackpadMoved(displacement: displacement) }
    }

    func dismissImmediately() {
        tearDownPanel()

        // Stop swallowing keys the moment the ring is gone, and drop the
        // captured window contents with it.
        TriggerMonitor.shared.orbitDidClose()
        WindowPreviewService.shared.flushCache()
    }

    /// 取消时让卡片沿着来时的路收回中心，再撤窗口。
    ///
    /// Only this path animates. Confirming a switch tears down at once, because
    /// there the ring would otherwise still be sitting over the app the user has
    /// already chosen — a wait the gesture cannot afford. Cancelling is going
    /// nowhere, so it can afford to put things back where they came from.
    private func dismissCancelled() {
        guard let model, panel != nil, !model.isCollapsing, !model.reducesMotion else {
            dismissImmediately()
            return
        }

        model.beginCollapse()
        dismissGeneration += 1
        let generation = dismissGeneration
        DispatchQueue.main.asyncAfter(deadline: .now() + OrbitPreferences.collapseDuration) { [weak self] in
            guard let self, self.dismissGeneration == generation else { return }
            self.dismissImmediately()
        }
    }

    private func tearDownPanel() {
        // 任何还挂着的收场动画就此作废：窗口已经要走了，或者已经换了一批。
        dismissGeneration += 1
        trackpadOwnsPanel = false
        pointerGeometry = nil
        for monitor in pointerMonitors { NSEvent.removeMonitor(monitor) }
        pointerMonitors.removeAll()
        model?.resetForDismissal()
        panel?.orderOut(nil)
        panel = nil
        scrim?.orderOut(nil)
        scrim = nil
        model = nil
    }

    private func confirmTriggerRelease() {
        guard let model else {
            dismissImmediately()
            return
        }
        keyboardLogger.notice(
            "keyboard released ring=\(model.activeRing.rawValue, privacy: .public) selected=\(model.selectedID ?? "none", privacy: .public) waitingForRing=\(model.isSwitchingRing, privacy: .public)"
        )
        model.triggerReleased()
    }

    private func handleKeyboardCommand(rawCommand: String?, value: String?) {
        if let model, let rawCommand, let command = OrbitKeyboardCommand(rawValue: rawCommand) {
            model.handle(command, value: value)
        }
        keyboardLogger.notice(
            "keyboard command=\(rawCommand ?? "nil", privacy: .public) value=\(value ?? "nil", privacy: .public) selected=\(self.model?.selectedID ?? "none", privacy: .public)"
        )
    }

    /// 确认槽位后切换应用，或在 Finder 中打开文件夹。
    private func activate(_ app: AppRecord) {
        dismissImmediately()
        if let folder = app.folderURL {
            openFolder(folder)
            return
        }
        let activated = app.bringToFront(raisingAllWindows: CharmstoneConfig.bringAllWindowsFront)
        activationLogger.notice(
            "activate app=\(app.id, privacy: .public) result=\(activated, privacy: .public)"
        )
    }

    private func openFolder(_ folder: URL) {
        let workspace = NSWorkspace.shared
        let finderID = "com.apple.finder"
        guard CharmstoneSlotTarget.isFolder(folder),
              let finder = workspace.urlForApplication(withBundleIdentifier: finderID) else {
            activationLogger.error("Folder unavailable: \(folder.path, privacy: .private)")
            showFolderOpenFailure(folder)
            return
        }
        NSApp.activate(ignoringOtherApps: true)
        NSApp.yieldActivation(toApplicationWithBundleIdentifier: finderID)
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.activates = true
        workspace.open([folder], withApplicationAt: finder, configuration: configuration) { _, error in
            if let error {
                activationLogger.error("Folder open failed: \(error.localizedDescription, privacy: .private)")
                Task { @MainActor in self.showFolderOpenFailure(folder) }
            } else {
                activationLogger.notice("Opened folder in Finder")
            }
        }
    }

    private func showFolderOpenFailure(_ folder: URL) {
        NSApp.activate(ignoringOtherApps: true)
        let alert = NSAlert()
        alert.messageText = NSLocalizedString("ring.folder.openFailed", comment: "Folder open error")
        alert.informativeText = folder.path
        alert.runModal()
    }

    private func makePanel(at location: CGPoint, model: OrbitRingViewModel, on screen: NSScreen?) -> OrbitPanel {
        // The panel grows with the number of cards, and again when the preview
        // panel is enabled, so ask the model for it.
        let size = model.panelSize
        let frame = frame(for: size, centeredAt: location, on: screen)
        let panel = OrbitPanel(
            contentRect: frame,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )

        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.appearance = Self.ringAppearance
        // 明确比暗场高一级，而不是靠两个同级窗口的排序碰运气。
        panel.level = Self.ringLevel
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient]
        /* 玻璃卡片在 AppKit 层，SwiftUI 层只负责图标与颜色高亮 */
        let container = NSView(frame: NSRect(origin: .zero, size: size))
        installRingContent(in: container, model: model, size: size)
        panel.contentView = container
        return panel
    }

    /// 初次唤时装一批卡片；玻璃层与 SwiftUI 图标层共用同一套逐张展开节奏。
    private func installRingContent(in container: NSView, model: OrbitRingViewModel, size: CGSize) {
        let glassLayer = OrbitGlassCardsLayer(model: model, size: size)
        let hosting = NSHostingView(rootView: OrbitRingView(model: model))
        hosting.frame = container.bounds
        container.addSubview(glassLayer)
        container.addSubview(hosting)
        guard !model.opensInstantly else { return }
        glassLayer.playDeploy()
    }

    private static let scrimLevel = NSWindow.Level.floating
    private static let ringLevel = NSWindow.Level(rawValue: NSWindow.Level.floating.rawValue + 1)

    /// 环和暗场共用一个外观 —— 它们是同一层，不能一个亮一个暗。
    ///
    /// Read once per summon rather than stored: the setting can change in the
    /// Settings window while no ring exists, and the next summon builds fresh
    /// panels anyway.
    private static var ringAppearance: NSAppearance? {
        OrbitPreferences.cardFinish.appearanceName.flatMap(NSAppearance.init(named:))
    }

    /// The cursor only selects which screen the ring belongs to; whether the
    /// ring then follows the cursor or snaps to that screen's center is a
    /// user preference.
    private func anchor(for cursorLocation: CGPoint, on screen: NSScreen?) -> CGPoint {
        switch OrbitPreferences.ringPlacement {
        case .cursor:
            return cursorLocation
        case .screenCenter:
            guard let visibleFrame = screen?.visibleFrame else {
                return cursorLocation
            }
            return CGPoint(x: visibleFrame.midX, y: visibleFrame.midY)
        }
    }

    private func screen(containing location: CGPoint) -> NSScreen? {
        // `NSMouseInRect` rather than `contains`: the latter leaves out the
        // frame's top edge, which is exactly where a pointer pinned against the
        // top of a display sits — and that display then lost to `NSScreen.main`.
        NSScreen.screens.first(where: { NSMouseInRect(location, $0.frame, false) }) ?? NSScreen.main
    }

    private func frame(for size: CGSize, centeredAt location: CGPoint, on screen: NSScreen?) -> NSRect {
        let visibleFrame = screen?.visibleFrame ?? NSRect(origin: .zero, size: size)
        let minimumX = visibleFrame.minX + 8
        let maximumX = max(minimumX, visibleFrame.maxX - size.width - 8)
        let minimumY = visibleFrame.minY + 8
        let maximumY = max(minimumY, visibleFrame.maxY - size.height - 8)

        return NSRect(
            x: min(max(location.x - size.width / 2, minimumX), maximumX),
            y: min(max(location.y - size.height / 2, minimumY), maximumY),
            width: size.width,
            height: size.height
        )
    }
}
