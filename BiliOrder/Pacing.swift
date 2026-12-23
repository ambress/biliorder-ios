//
//  Pacing.swift  —  逐函数移植自 Android Pacing.kt（纯数学，无网络）
//

import Foundation

enum Pacing {

    static let REQUESTS_PER_ROUND = 2
    static let MIN_IN_FLIGHT = 1
    static let MAX_IN_FLIGHT = 32
    static let DEFAULT_IN_FLIGHT = 16
    static let WINDOW_HEADROOM = 1.25

    enum Bottleneck { case interval, window }

    /// interval ± jitter（对称，均值 0）；jitter=0 时等于 interval
    static func waitMs<R: RandomNumberGenerator>(intervalMs: Int, jitterMs: Int, rnd: inout R) -> Int {
        var offset = 0
        if jitterMs > 0 {
            let span = jitterMs * 2 + 1
            let r = Int.random(in: 0..<span, using: &rnd) - jitterMs
            offset = r
        }
        return max(0, intervalMs + offset)
    }

    static func waitMs(intervalMs: Int, jitterMs: Int) -> Int {
        var r = SystemRandomNumberGenerator()
        return waitMs(intervalMs: intervalMs, jitterMs: jitterMs, rnd: &r)
    }

    static func expectedWaitMs(_ intervalMs: Int) -> Int { max(0, intervalMs) }

    static func clampWindow(_ window: Int) -> Int { min(max(window, MIN_IN_FLIGHT), MAX_IN_FLIGHT) }

    static func plannedSendPerSec(_ intervalMs: Int) -> Double {
        if intervalMs <= 0 { return .infinity }
        return 1000.0 / Double(intervalMs)
    }

    static func cycleRttMs(confirm: Int, create: Int) -> Int { max(0, confirm) + max(0, create) }

    static func windowThroughputPerSec(window: Int, rttMs: Int) -> Double {
        if rttMs <= 0 { return .infinity }
        return Double(clampWindow(window)) * 1000.0 / Double(rttMs)
    }

    static func suggestedWindow(_ intervalMs: Int, cycleRttMs: Int) -> Int {
        if cycleRttMs <= 0 { return 0 }
        let need = plannedSendPerSec(intervalMs) * Double(cycleRttMs) / 1000.0 * WINDOW_HEADROOM
        if need.isInfinite { return MAX_IN_FLIGHT }
        return clampWindow(Int(ceil(need)))
    }

    static func plannedCreatePerSec(_ intervalMs: Int, window: Int, rttMs: Int) -> Double {
        min(plannedSendPerSec(intervalMs), windowThroughputPerSec(window: window, rttMs: rttMs))
    }

    static func plannedRequestPerSec(_ intervalMs: Int, window: Int, rttMs: Int) -> Double {
        Double(REQUESTS_PER_ROUND) * plannedCreatePerSec(intervalMs, window: window, rttMs: rttMs)
    }

    static func bottleneckOf(_ intervalMs: Int, window: Int, rttMs: Int) -> Bottleneck {
        plannedSendPerSec(intervalMs) <= windowThroughputPerSec(window: window, rttMs: rttMs) ? .interval : .window
    }

    static func measuredPerSec(_ count: Int, elapsedMs: Int) -> Double {
        if count <= 0 || elapsedMs <= 0 { return 0 }
        return Double(count) * 1000.0 / Double(elapsedMs)
    }

    static func avgGapMs(_ sumMs: Int, sentCount: Int) -> Int {
        let n = sentCount - 1
        return n > 0 ? sumMs / n : 0
    }
}
