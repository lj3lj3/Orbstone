//
//  TrackpadGestureMonitor.swift
//  Orbit
//
//  Charmstone 的触控板触发链路：gesture 位事件 tap + allTouches + Input Monitoring。
//

import AppKit
import CoreGraphics
import IOKit.hidsystem
import OSLog
import Security

private let trackpadGestureLogger = Logger(subsystem: "app.orbstone.local", category: "TrackpadGesture")

/// 监听 `NSEventTypeGesture` 并交给 `RestToOneRecognizer` 判定是否唤出圆环。
@MainActor
final class TrackpadGestureMonitor {
    static let shared = TrackpadGestureMonitor()

    private var tap: CFMachPort?
    private var runLoopSource: CFRunLoopSource?
    private var recognizer: RestToOneRecognizer?

    private init() {}

    /// linker-signed 的调试构建把 Info.plist 留在签名之外，TCC 认不出稳定身份，
    /// IOHIDCheckAccess / CGPreflightListenEventAccess 都会无条件报 granted。
    /// 这种构建下权限状态不可信，一律按未授权处理，让用户看到引导提示。
    private static let isLinkerSignedBuild: Bool = {
        var code: SecCode?
        guard SecCodeCopySelf([], &code) == errSecSuccess, let code else { return false }
        var staticCode: SecStaticCode?
        guard SecCodeCopyStaticCode(code, [], &staticCode) == errSecSuccess,
              let staticCode else { return false }
        var info: CFDictionary?
        guard SecCodeCopySigningInformation(staticCode, [], &info) == errSecSuccess,
              let flags = (info as? [String: Any])?[kSecCodeInfoFlags as String] as? NSNumber
        else { return false }
        /* 签名标志位来自 Security/CSCommon.h 的 SecCodeSignatureFlags */
        return flags.uint32Value & SecCodeSignatureFlags.linkerSigned.rawValue != 0
    }()

    /// Input Monitoring 权限状态；全局读触控板接触帧必须要它。
    static var inputMonitoringGranted: Bool {
        guard !isLinkerSignedBuild else { return false }
        return IOHIDCheckAccess(kIOHIDRequestTypeListenEvent) == kIOHIDAccessTypeGranted
    }

    /// 第一次启用手势时向系统申请权限。
    static func requestInputMonitoring() {
        guard !inputMonitoringGranted else { return }
        IOHIDRequestAccess(kIOHIDRequestTypeListenEvent)
    }

    /// 装上 gesture 位事件 tap；已有启用的监听、或用户关掉手势时什么都不做。
    ///
    /// AppKit 的全局事件监听不投递 `NSEventTypeGesture`，只有 `CGEventTap`
    /// 用 gesture 位掩码才能拿到触控板接触帧，这也是原版 `MouseGestureManager` 的做法。
    func start() {
        guard CharmstoneConfig.trackpadGestureEnabled else { return }
        if let tap {
            guard !CGEvent.tapIsEnabled(tap: tap) else { return }
            stop()
        }
        let recognizer = RestToOneRecognizer(
            requiredTouches: CharmstoneConfig.restToOneTouches,
            restDwell: CharmstoneConfig.restDwell
        )
        var previousCursor: CGPoint?
        recognizer.onAction = { action in
            let cursor = NSEvent.mouseLocation
            if action == .move, cursor == previousCursor { return }
            previousCursor = cursor
            // 按接触帧的顺序处理窗口，避免在 Quartz 回调内做 UI 工作。
            DispatchQueue.main.async {
                if action == .summon { trackpadGestureLogger.info("Rest-to-One recognized") }
                if action == .release { trackpadGestureLogger.info("Rest-to-One released") }
                OrbitWindowController.shared.handleTrackpadAction(action, cursor: cursor)
            }
        }
        /* gesture 位来自 NSEvent.EventTypeMask.gesture，CGEventTypes.h 未给该类型命名 */
        let gestureMask = CGEventMask(NSEvent.EventTypeMask.gesture.rawValue)
        guard let tap = CGEvent.tapCreate(
            tap: .cgSessionEventTap,
            place: .headInsertEventTap,
            options: .listenOnly,
            eventsOfInterest: gestureMask,
            callback: gestureTapCallback,
            userInfo: Unmanaged.passUnretained(self).toOpaque()
        ) else { return }
        let source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, tap, 0)
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        CGEvent.tapEnable(tap: tap, enable: true)
        self.recognizer = recognizer
        self.tap = tap
        runLoopSource = source
    }

    /// 配置变化时按新的手指数量重建识别器。
    func restart() {
        stop()
        start()
    }

    func stop() {
        if let tap {
            CGEvent.tapEnable(tap: tap, enable: false)
            CFMachPortInvalidate(tap)
        }
        if let runLoopSource { CFRunLoopRemoveSource(CFRunLoopGetMain(), runLoopSource, .commonModes) }
        tap = nil
        runLoopSource = nil
        recognizer?.cancel()
        recognizer = nil
    }

    fileprivate func recoverDisabledTap(reason: CGEventType) {
        guard let tap, !CGEvent.tapIsEnabled(tap: tap) else { return }
        trackpadGestureLogger.notice("Trackpad event tap disabled with event type \(reason.rawValue, privacy: .public)")
        guard Self.inputMonitoringGranted else {
            stop()
            return
        }

        // 停用期间抬手帧可能丢失，恢复后从下一次完整手势开始。
        recognizer?.cancel()
        CGEvent.tapEnable(tap: tap, enable: true)
        if CGEvent.tapIsEnabled(tap: tap) {
            trackpadGestureLogger.info("Trackpad event tap re-enabled")
        } else {
            start()
        }
    }

    /// 回调挂在主 runloop 上，接触帧与方向键链路串行处理。
    fileprivate func receiveGesture(_ event: NSEvent) {
        guard let recognizer else { return }
        let touches = event.allTouches()
        // macOS 会在接触帧之间发空事件，只有带触点状态的帧才能表示抬手。
        guard !touches.isEmpty else { return }
        if touches.contains(where: { $0.phase == .cancelled }) {
            recognizer.cancel()
            return
        }
        let activeTouches = touches.filter { !$0.phase.intersection(.touching).isEmpty }
        guard !activeTouches.isEmpty || touches.contains(where: { $0.phase == .ended }) else { return }
        recognizer.receive(touchCount: activeTouches.count, timestamp: event.timestamp)
    }
}

/// C 函数指针回调不能捕获上下文，事件经 userInfo 回传给单例监听器。
private let gestureTapCallback: CGEventTapCallBack = { _, type, event, refcon in
    guard let refcon else { return Unmanaged.passUnretained(event) }
    let monitor = Unmanaged<TrackpadGestureMonitor>.fromOpaque(refcon).takeUnretainedValue()
    switch type {
    case .tapDisabledByTimeout, .tapDisabledByUserInput:
        DispatchQueue.main.async { monitor.recoverDisabledTap(reason: type) }
    default:
        if let nsEvent = NSEvent(cgEvent: event), nsEvent.type == .gesture {
            MainActor.assumeIsolated { monitor.receiveGesture(nsEvent) }
        }
    }
    return Unmanaged.passUnretained(event)
}
