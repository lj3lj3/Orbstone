//
//  TriggerMonitor.swift
//  Orbit
//
//  Watches modifier and keyboard events so Orbit can be summoned without
//  taking over a permanent global shortcut.
//

import ApplicationServices
import AppKit
import CoreGraphics
import IOKit.hid
import OSLog

private let keyboardTriggerLogger = Logger(subsystem: "app.orbstone.local", category: "KeyboardTrigger")

private let physicalEscapeCallback: IOHIDValueCallback = { _, result, _, value in
    guard result == kIOReturnSuccess else { return }
    let element = IOHIDValueGetElement(value)
    guard IOHIDElementGetUsagePage(element) == kHIDPage_KeyboardOrKeypad,
          IOHIDElementGetUsage(element) == kHIDUsage_KeyboardEscape else { return }
    let pressed = IOHIDValueGetIntegerValue(value) != 0
    MainActor.assumeIsolated { TriggerMonitor.shared.receivePhysicalEscape(pressed: pressed) }
}

/// 事件 tap 的回调。必须是一个普通的 C 函数指针，所以是 `nonisolated`；它的
/// run loop source 挂在主 run loop 上，回调一定跑在主线程，`assumeIsolated`
/// 在这里是成立的断言而不是赌。
nonisolated private func orbitEventTapCallback(
    proxy: CGEventTapProxy,
    type: CGEventType,
    event: CGEvent,
    refcon: UnsafeMutableRawPointer?
) -> Unmanaged<CGEvent>? {
    let flags = event.flags
    let keyCode = event.getIntegerValueField(.keyboardEventKeycode)
    let shouldConsumeKeyDown = MainActor.assumeIsolated {
        TriggerMonitor.shared.handleTapEvent(type: type, flags: flags, keyCode: keyCode)
    }

    // An active tap can discard navigation keys after Orbit is visible. This
    // keeps Tab/arrows/number/letter commands from also reaching the app that
    // was active underneath the ring.
    return shouldConsumeKeyDown ? nil : Unmanaged.passUnretained(event)
}

extension TriggerMonitor {
    /// 回调里要做的事：先同步判断这个按键要不要吞，其余的放到下一拍处理，
    /// 让回调尽快返回 —— 回调慢了，系统会把整个 tap 停掉。
    fileprivate func handleTapEvent(type: CGEventType, flags: CGEventFlags, keyCode: Int64) -> Bool {
        if type == .keyDown, keyCode == 53, triggerPressed, physicalEscapeOwnsKey { return true }

        // 事件自带的修饰键是"组合键是否按着"的真值；状态位 triggerPressed 由
        // 延后执行的 handleFlagsChanged 维护，快速和弦时可能还没来得及置位。
        let required = CharmstoneConfig.summonFlags
        let flagsMatch = !required.isEmpty && flags.contains(required)

        // 触发键没按着、环也没开：这一次按键、点击或滚轮跟 Orbit 没有关系，原样
        // 放行，不在主线程上再排一次队。修饰键的变化和 tap 被停掉永远要处理。
        switch type {
        case .keyDown:
            guard triggerPressed || orbitHasOpened || flagsMatch else { return false }
        case .leftMouseDown, .rightMouseDown, .otherMouseDown, .scrollWheel:
            guard triggerPressed || orbitHasOpened else { return false }
        default:
            break
        }

        let service = self
        let direction = type == .keyDown
            ? CharmstoneArrow.direction(for: keyCode, ijklEnabled: CharmstoneConfig.ijklDirectionsEnabled)
            : nil
        // 用于唤出的第一个方向键也由 Orbit 消费，避免同时触发前台应用的快捷键。
        let summonsRing = direction != nil && !orbitHasOpened
            && CharmstoneConfig.arrowKeysDisplays && flagsMatch
        let shouldConsumeKeyDown = type == .keyDown && (orbitIsOpen || summonsRing)

        DispatchQueue.main.async {
            switch type {
            case .flagsChanged:
                service.handleFlagsChanged(flags)
            case .keyDown:
                service.handleKeyDown(keyCode: keyCode, direction: direction, summonsRing: summonsRing)
            // 长按模式下点鼠标或滚滚轮要撤销待发召唤；方向键模式没有计时器，
            // 再调 abandonPendingSummon 只会把整段组合键锁死。
            case .leftMouseDown, .rightMouseDown, .otherMouseDown, .scrollWheel:
                guard !CharmstoneConfig.arrowKeysDisplays else { break }
                service.abandonPendingSummon()
            case .tapDisabledByTimeout, .tapDisabledByUserInput:
                service.recoverDisabledTap()
            default:
                break
            }
        }
        return shouldConsumeKeyDown
    }
}

final class TriggerMonitor {
    static let shared = TriggerMonitor()

    private var eventTap: CFMachPort?
    private var runLoopSource: CFRunLoopSource?
    private var physicalEscapeMonitor: IOHIDManager?
    private var physicalEscapeOwnsKey = false
    private var listening = false
    private var triggerPressed = false
    private var orbitHasOpened = false
    private var pressToken = UUID()
    private var clearKeyPressed = false
    /// 触控板手势唤出的环不依赖修饰键，单独记账才能继续吞键与收方向键命令。
    private var gestureOwnsRing = false

    /// Gates key swallowing. Deliberately checks the *live* modifier state
    /// rather than trusting `orbitHasOpened` alone: if a release event is ever
    /// missed — lock screen, Mission Control, fast user switching — that flag
    /// stays true and the tap would silently eat every keystroke on the
    /// system, with no ring on screen to explain why.
    fileprivate var orbitIsOpen: Bool {
        guard orbitHasOpened else { return false }
        if gestureOwnsRing { return true }
        let required = CharmstoneConfig.summonFlags
        guard !required.isEmpty else { return false }
        return CGEventSource.flagsState(.combinedSessionState).contains(required)
    }

    /// The ring can close without the trigger being released — Escape, a
    /// click on the hub, activating an app. Keys must stop being swallowed at
    /// that moment, not whenever the modifier happens to come up.
    func orbitDidClose() {
        orbitHasOpened = false
        clearKeyPressed = false
        gestureOwnsRing = false
    }

    /// 触控板 Rest-to-One 手势唤出后，把事件 tap 切到「环已打开」状态。
    func gestureDidSummon() {
        orbitHasOpened = true
        gestureOwnsRing = true
        /* 手势不按修饰键，残留的按下状态会在下一次 flagsChanged 误报触发键释放 */
        triggerPressed = false
    }

    /// Tapped while the ring is open, this clears the current selection.
    /// `nil` when the user has turned the shortcut off.
    private var clearSelectionFlag: CGEventFlags? {
        let key = OrbitPreferences.clearSelectionKey
        guard key != .none else { return nil }
        return key.eventFlags
    }

    private init() {}

    static func accessibilityIsTrusted() -> Bool {
        AXIsProcessTrusted()
    }

    /// 装上事件 tap；已经装着且还活着就什么都不做。没有权限时改为等权限。
    ///
    /// A tap that macOS switched off — Accessibility revoked, then granted
    /// again — stays off for good, and re-enabling it does nothing. It used to
    /// count as "listening" all the same, so the menu showed the permission as
    /// granted while the trigger stayed dead until a relaunch. Such a tap is
    /// torn down and built again.
    func beginMonitoring() {
        guard Self.accessibilityIsTrusted() else {
            waitForAccessibility()
            return
        }
        stopWaitingForAccessibility()

        if listening {
            if let eventTap, CGEvent.tapIsEnabled(tap: eventTap) {
                startPhysicalEscapeMonitoring()
                return
            }
            endMonitoring()
        }

        // 鼠标和滚轮只用来"撤销一次待发的召唤"，从不被吞掉。刻意不订阅
        // mouseMoved/mouseDragged：按住 ⌥ 光是移动鼠标仍然是一次合法的召唤，
        // 而且那两个事件每秒上百次，白白让每一次都过一遍 tap。
        let types: [CGEventType] = [
            .flagsChanged, .keyDown,
            .leftMouseDown, .rightMouseDown, .otherMouseDown, .scrollWheel
        ]
        let mask = types.reduce(CGEventMask(0)) { $0 | (CGEventMask(1) << $1.rawValue) }

        guard let tap = CGEvent.tapCreate(
            tap: .cgSessionEventTap,
            place: .headInsertEventTap,
            options: .defaultTap,
            eventsOfInterest: mask,
            callback: orbitEventTapCallback,
            userInfo: nil
        ) else {
            return
        }

        guard let source = CFMachPortCreateRunLoopSource(nil, tap, 0) else {
            return
        }

        eventTap = tap
        runLoopSource = source
        listening = true
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        startPhysicalEscapeMonitoring()
    }

    private func startPhysicalEscapeMonitoring() {
        guard physicalEscapeMonitor == nil, TrackpadGestureMonitor.inputMonitoringGranted else { return }

        let manager = IOHIDManagerCreate(kCFAllocatorDefault, 0)
        IOHIDManagerSetDeviceMatching(manager, [
            kIOHIDDeviceUsagePageKey: Int(kHIDPage_GenericDesktop),
            kIOHIDDeviceUsageKey: Int(kHIDUsage_GD_Keyboard),
        ] as CFDictionary)
        IOHIDManagerSetInputValueMatchingMultiple(manager, [[
            kIOHIDElementUsagePageKey: Int(kHIDPage_KeyboardOrKeypad),
            kIOHIDElementUsageKey: Int(kHIDUsage_KeyboardEscape),
        ]] as CFArray)
        IOHIDManagerRegisterInputValueCallback(manager, physicalEscapeCallback, nil)
        IOHIDManagerScheduleWithRunLoop(manager, CFRunLoopGetMain(), CFRunLoopMode.commonModes.rawValue)

        let result = IOHIDManagerOpen(manager, 0)
        // 部分设备可能已被键盘映射工具独占，其他设备仍可投递 Esc。
        guard result == kIOReturnSuccess || result == kIOReturnExclusiveAccess else {
            IOHIDManagerUnscheduleFromRunLoop(manager, CFRunLoopGetMain(), CFRunLoopMode.commonModes.rawValue)
            IOHIDManagerClose(manager, 0)
            return
        }
        physicalEscapeMonitor = manager
    }

    fileprivate func receivePhysicalEscape(pressed: Bool) {
        if !pressed {
            physicalEscapeOwnsKey = false
            return
        }
        guard triggerPressed, orbitHasOpened, !gestureOwnsRing else { return }
        physicalEscapeOwnsKey = true
        cancelFromEscape()
        keyboardTriggerLogger.notice("Physical Escape cancelled keyboard ring")
    }

    func endMonitoring() {
        cancelPendingPress()
        triggerPressed = false
        orbitHasOpened = false
        clearKeyPressed = false
        physicalEscapeOwnsKey = false

        if let physicalEscapeMonitor {
            IOHIDManagerUnscheduleFromRunLoop(physicalEscapeMonitor, CFRunLoopGetMain(), CFRunLoopMode.commonModes.rawValue)
            IOHIDManagerClose(physicalEscapeMonitor, 0)
            self.physicalEscapeMonitor = nil
        }

        if let source = runLoopSource {
            CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes)
        }
        if let tap = eventTap {
            CGEvent.tapEnable(tap: tap, enable: false)
        }

        runLoopSource = nil
        eventTap = nil
        listening = false
    }

    /// 系统把 tap 停掉了（回调太慢，或者权限被收回）。
    ///
    /// With the permission still in place the tap is switched back on. Any
    /// modifier change that happened while it was off was never delivered, so
    /// the live modifier state is replayed once — otherwise a trigger released
    /// in that gap would leave the ring waiting for a release that already
    /// happened. Without the permission the tap is dropped, and Orbit waits for
    /// the permission to come back.
    fileprivate func recoverDisabledTap() {
        guard Self.accessibilityIsTrusted(), let eventTap else {
            endMonitoring()
            waitForAccessibility()
            return
        }
        CGEvent.tapEnable(tap: eventTap, enable: true)
        keyboardTriggerLogger.notice("Event tap re-enabled after macOS disabled it")
        handleFlagsChanged(CGEventSource.flagsState(.combinedSessionState))
    }

    /// 没有辅助功能权限时，隔一会儿看一眼；权限一到就把 tap 装上。
    ///
    /// The person granting the permission is in System Settings, not in Orbit,
    /// so Orbit gets no activation to react to. Checking on a slow timer means
    /// the trigger starts working the moment the switch is flipped, without a
    /// relaunch or a click on the menu bar icon first.
    private var accessibilityWait: Timer?

    private func waitForAccessibility() {
        guard accessibilityWait == nil else { return }
        accessibilityWait = Timer.scheduledTimer(
            withTimeInterval: OrbitPreferences.accessibilityPollInterval,
            repeats: true
        ) { _ in
            MainActor.assumeIsolated {
                guard Self.accessibilityIsTrusted() else { return }
                TriggerMonitor.shared.beginMonitoring()
            }
        }
    }

    private func stopWaitingForAccessibility() {
        accessibilityWait?.invalidate()
        accessibilityWait = nil
    }

    fileprivate func handleFlagsChanged(_ flags: CGEventFlags) {
        /* 修饰键组合与 Charmstone 的 reticleFlags 对齐 */
        let required = CharmstoneConfig.summonFlags
        guard !required.isEmpty else { return }

        // Track the clear key on its own edge, so holding it down does not
        // fire repeatedly and releasing it does nothing.
        let clearDown = clearSelectionFlag.map(flags.contains) ?? false
        if orbitHasOpened, clearDown, !clearKeyPressed {
            post(.deselect)
        }
        clearKeyPressed = clearDown

        let pressed = flags.contains(required)
        if pressed {
            guard !triggerPressed else { return }
            physicalEscapeOwnsKey = false
            triggerPressed = true
            guard !CharmstoneConfig.arrowKeysDisplays else { return }
            let token = UUID()
            pressToken = token

            DispatchQueue.main.asyncAfter(deadline: .now() + OrbitPreferences.summonHoldDuration / 1_000) { [weak self] in
                guard let self,
                      self.triggerPressed,
                      self.pressToken == token,
                      !self.orbitHasOpened else { return }

                self.orbitHasOpened = true
                NotificationCenter.default.post(
                    name: .orbitSummonRequested,
                    object: NSValue(point: NSEvent.mouseLocation)
                )
            }
        } else if triggerPressed {
            triggerPressed = false
            cancelPendingPress()

            /* 手势唤出的环由 Esc / 选中 / 取消收场，修饰键释放不能顺手关掉它 */
            guard !gestureOwnsRing else { return }
            if orbitHasOpened {
                orbitHasOpened = false
                NotificationCenter.default.post(name: .orbitTriggerReleased, object: nil)
            }
        }
    }

    /// 按住触发键期间碰了别的输入，就把这次待发的召唤作废。
    ///
    /// ⌥ 长按 150ms 无条件唤出，是 Orbit 最容易被误触发的地方：⌥+←/→ 按词移动
    /// 光标、⌥+delete 删词、⌥ 拖拽复制文件，全都要按住 ⌥ 远超 150ms。以前只有
    /// "松开触发键"和"按下第二个修饰键"能撤销计时器，普通按键根本不参与判定，
    /// 于是圆环会在打字打到一半时跳出来，并从那一刻起开始吞掉后面每一次按键。
    ///
    /// 作废之后要重新按一次触发键才能召唤，这跟所有长按手势的约定一致。已经开着
    /// 的环不受影响 —— 那时候按键是命令，不是打字。
    fileprivate func abandonPendingSummon() {
        guard !orbitHasOpened, triggerPressed else { return }
        triggerPressed = false
        cancelPendingPress()
    }

    /// 首个方向和唤出一起提交，松键时已经有明确的选中项。
    private func summon(with arrow: CharmstoneArrow, at point: CGPoint) {
        orbitHasOpened = true
        NotificationCenter.default.post(
            name: .orbitSummonRequested,
            object: NSValue(point: point),
            userInfo: ["initialDirection": arrow]
        )
    }

    fileprivate func handleKeyDown(keyCode: Int64, direction: CharmstoneArrow?, summonsRing: Bool) {
        /* 与 Charmstone 一致：按住修饰键组合再按方向键即唤出，并选中该方向卡片 */
        if !orbitHasOpened {
            guard summonsRing, let direction else {
                keyboardTriggerLogger.notice("Pending summon abandoned keyCode=\(keyCode, privacy: .public)")
                abandonPendingSummon()
                return
            }
            /* flagsChanged 可能还没执行，用事件自带的修饰键把状态补上，松键才有释放路径 */
            triggerPressed = true
            keyboardTriggerLogger.notice("Summoned with direction=\(direction.rawValue, privacy: .public)")
            summon(with: direction, at: NSEvent.mouseLocation)
            return
        }

        if let direction {
            post(.direction, value: direction.rawValue)
            return
        }

        switch keyCode {
        case 53:
            cancelFromEscape()
        case 36, 76:
            post(.activate)
        case 48:
            post(.next)
        case 18, 19, 20, 21, 23, 22, 26, 28, 25:
            guard OrbitPreferences.numericShortcutsEnabled else { return }
            post(.number, value: number(for: keyCode))
        default:
            guard OrbitPreferences.letterShortcutsEnabled,
                  let letter = letter(for: keyCode) else { return }
            post(.letter, value: letter)
        }
    }

    private func cancelFromEscape() {
        // 先清掉打开状态，紧随 Esc 的组合键松开不会发出确认。
        orbitDidClose()
        post(.cancel)
    }

    private func post(_ command: OrbitKeyboardCommand, value: String? = nil) {
        var userInfo: [AnyHashable: Any] = ["command": command.rawValue]
        if let value {
            userInfo["value"] = value
        }
        NotificationCenter.default.post(name: .orbitKeyboardCommand, object: nil, userInfo: userInfo)
    }

    private func cancelPendingPress() {
        pressToken = UUID()
    }

    private func number(for keyCode: Int64) -> String {
        [18: "1", 19: "2", 20: "3", 21: "4", 23: "5", 22: "6", 26: "7", 28: "8", 25: "9"][keyCode] ?? ""
    }

    private func letter(for keyCode: Int64) -> String? {
        [
            0: "a", 1: "s", 2: "d", 3: "f", 4: "h", 5: "g", 6: "z", 7: "x", 8: "c", 9: "v",
            11: "b", 12: "q", 13: "w", 14: "e", 15: "r", 16: "y", 17: "t", 31: "o", 32: "u",
            34: "i", 35: "p", 37: "l", 38: "j", 40: "k", 45: "n", 46: "m"
        ][keyCode]
    }
}
