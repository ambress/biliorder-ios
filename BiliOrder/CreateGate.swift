//
//  CreateGate.swift
//  下单闸门（create 唯一出口）—— Android 版 CreateGate.kt 的直接移植。
//
//  实测依据（2026-10-16）：
//    同时 1 发 create -> 0% 异常；同时 2 发 -> 33% 「前方拥挤」；同时 8 发 -> 96%
//    顺序发送 310 发 -> 全程 0 拥挤 0 412（额度 ~300 发 / 16 分钟）
//    412 之后 create 端点全灭 795~931 秒
//

import Foundation

enum CreateGateResult: Equatable { case send, busy, tooSoon, braked }

final class CreateGate {
    static let shared = CreateGate()

    static let minIntervalMs: Double = 30
    static let brakeMs: Double = 16 * 60 * 1000
    static let brakedConfirmIntervalMs: Double = 1000

    private let defaults = UserDefaults.standard
    private let keyBrakedUntil = "order_gate.braked_until"
    private let keyBrakeCount = "order_gate.brake_count"

    private let lock = NSLock()
    private var busy = false
    private var lastCreateAt: Double = 0
    private var brakedUntil: Double = 0
    private var brakeCount: Int = 0

    private(set) var createSent = 0
    private(set) var crowdedCount = 0
    private(set) var busySkip = 0

    private init() {
        brakedUntil = defaults.double(forKey: keyBrakedUntil)
        brakeCount = defaults.integer(forKey: keyBrakeCount)
    }

    func isBraked(now: Double = Date().timeIntervalSince1970 * 1000) -> Bool {
        lock.lock(); defer { lock.unlock() }
        refreshBrakeLocked(now)
        return now < brakedUntil
    }

    func brakeRemainMs(now: Double = Date().timeIntervalSince1970 * 1000) -> Double {
        lock.lock(); defer { lock.unlock() }
        return max(0, brakedUntil - now)
    }

    private func refreshBrakeLocked(_ now: Double) {
        if brakedUntil != 0 && now >= brakedUntil {
            brakedUntil = 0
            defaults.set(0, forKey: keyBrakedUntil)
        }
    }

    func tryAcquire(now: Double = Date().timeIntervalSince1970 * 1000) -> CreateGateResult {
        lock.lock(); defer { lock.unlock() }
        refreshBrakeLocked(now)
        if now < brakedUntil { return .braked }
        if now - lastCreateAt < CreateGate.minIntervalMs {
            busySkip += 1
            return .tooSoon
        }
        if busy {
            busySkip += 1
            return .busy
        }
        busy = true
        lastCreateAt = now
        createSent += 1
        return .send
    }

    /// create 响应回来必须调用一次：释放闸门 + 判定是否刹车
    func finish(message: String, now: Double = Date().timeIntervalSince1970 * 1000) {
        lock.lock(); defer { lock.unlock() }
        busy = false
        let msg = message
        if msg.contains("前方拥挤") || msg.contains("稍后重新提交") {
            crowdedCount += 1
            return
        }
        let hard = msg.contains("http=412") || msg.contains("http=403") || msg.contains("http=429")
        if hard {
            brakedUntil = now + CreateGate.brakeMs
            brakeCount += 1
            defaults.set(brakedUntil, forKey: keyBrakedUntil)
            defaults.set(brakeCount, forKey: keyBrakeCount)
        }
    }

    func clearBrake() {
        lock.lock(); defer { lock.unlock() }
        brakedUntil = 0
        defaults.set(0, forKey: keyBrakedUntil)
    }

    func resetCounters() {
        lock.lock(); defer { lock.unlock() }
        createSent = 0; crowdedCount = 0; busySkip = 0; busy = false
    }

    func statusText() -> String {
        let now = Date().timeIntervalSince1970 * 1000
        lock.lock(); let remain = brakedUntil - now; let c = createSent; let cr = crowdedCount
        let skip = busySkip; let bc = brakeCount; let busyNow = busy; lock.unlock()
        if remain > 0 {
            return "⛔ 刹车中 剩 \(Int(remain / 1000))s（create 一发不打，confirm 降到 1/s）｜历史刹车 \(bc) 次"
        }
        return "闸门 \(busyNow ? "占用" : "空闲")｜已发 create \(c)｜拥挤 \(cr)｜挡掉 \(skip)" + (bc > 0 ? "｜刹车 \(bc) 次" : "")
    }
}
