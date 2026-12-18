//
//  RestToOneRecognizer.swift
//  Orbit
//
//  Charmstone 的触控板触发手势：N 指静止（rest）后收成单指（one）即唤出。
//

import Foundation

/// 从「多指静止」到「单指」的状态机，输入是 `NSEvent.allTouches()` 的接触数与事件时间戳。
///
/// 对应原版 `RestToOneRecognizer` 的 `restEvent` / `moreThanRestTimestamp` /
/// `triggered`：静止点之后必须再见到一帧（不能只有静止那一帧），且静止要持续够久；
/// 早于静止点的乱序帧直接忽略，等价于原版的 `lessThanRestTimestamp` 判定。
final class RestToOneRecognizer {
    enum Action: Equatable {
        case summon
        case move
        case release
        case cancel
    }

    var onAction: ((Action) -> Void)?

    /// 静止需要的手指数，来源是 Charmstone 的 `restToOneTouches`。
    let requiredTouches: Int
    /// 静止的最短持续时间，避免放手指的瞬间误触。
    let restDwell: TimeInterval

    private var restTimestamp: TimeInterval?
    private var sawAfterRestTimestamp = false
    private var triggered = false

    init(requiredTouches: Int, restDwell: TimeInterval = 0.15) {
        self.requiredTouches = requiredTouches
        self.restDwell = restDwell
    }

    func receive(touchCount: Int, timestamp: TimeInterval) {
        if let restTimestamp, timestamp < restTimestamp { return }
        if touchCount == 0 {
            let wasTriggered = triggered
            reset()
            if wasTriggered { onAction?(.release) }
            return
        }
        if triggered {
            if touchCount == 1 { onAction?(.move) }
            return
        }

        guard let rest = restTimestamp else {
            if touchCount >= requiredTouches { restTimestamp = timestamp }
            return
        }
        if timestamp > rest { sawAfterRestTimestamp = true }

        /* 还停在静止状态，继续累计 */
        if touchCount >= requiredTouches { return }

        if touchCount == 1 {
            guard sawAfterRestTimestamp, timestamp - rest >= restDwell else { return }
            triggered = true
            onAction?(.summon)
        }
        /* 抬起多指时会经过 3/2 指等中间帧，复位会挡掉真实手势，只在全离开时重来 */
    }

    func cancel() {
        let wasTriggered = triggered
        reset()
        if wasTriggered { onAction?(.cancel) }
    }

    private func reset() {
        restTimestamp = nil
        sawAfterRestTimestamp = false
        triggered = false
    }
}
