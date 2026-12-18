//
//  OrbitNotifications.swift
//  Orbit
//

import Foundation

/// Orbit 内部各层之间的广播。
///
/// The event tap lives outside SwiftUI and must not reach into window controllers
/// directly, so everything it observes is republished as a notification and the
/// UI layer subscribes. Names are reverse-DNS so they can never collide with a
/// notification posted by AppKit or by another process's injected bundle.
extension Notification.Name {
    /// 长按组合键或按组合键加方向键，唤出环形界面。
    ///
    /// `object` 里装着一个 `NSValue` 包裹的屏幕坐标点，表示环该以哪里为中心。
    /// 方向键唤出时，`initialDirection` 随通知一起传给开环逻辑。
    static let orbitSummonRequested = Notification.Name("app.orbit.summonRequested")

    /// 触发键已松开。
    static let orbitTriggerReleased = Notification.Name("app.orbit.triggerReleased")

    /// 环形界面显示期间按下了一个被拦截的按键。
    static let orbitKeyboardCommand = Notification.Name("app.orbit.keyboardCommand")

    /// 近远环切换，换一批卡片时通知玻璃层与 SwiftUI 过渡。
    static let orbitRingChanged = Notification.Name("app.orbit.ringChanged")

    /// 选中卡片变化，userInfo 的 index 为卡片序号，未选中时为 -1。
    static let orbitSelectionChanged = Notification.Name("app.orbit.selectionChanged")
}

/// 环形界面打开时，键盘事件被翻译成的动作。
enum OrbitKeyboardCommand: String {
    case next
    case previous
    case activate
    case cancel
    /// 清空当前选择，但不关闭环形界面。
    case deselect
    /// 在预览面板里，于选中应用的多个窗口之间移动。
    case nextWindow
    case previousWindow
    case number
    case letter
    /// 选中四方向固定槽位，value 为方向名称。
    case direction
}
