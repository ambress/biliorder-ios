//
//  Log.swift  —  DebugLog + LogThrottle 的移植（对齐 Android DebugLog.kt / LogThrottle.kt）
//

import Foundation

final class BLog: ObservableObject {
    static let shared = BLog()
    @Published private(set) var lines: [String] = []

    /// 与 Android DebugLog 两级日志一致：brief（默认，折叠）+ verbose（全文）
    private(set) var isVerbose = false

    private let lock = NSLock()
    private var fileURL: URL?
    private var briefStates: [String: LogThrottle.State] = [:]

    private static let repeatWindowMs: Int64 = 3000

    private init() {
        let dir = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first
        fileURL = dir?.appendingPathComponent("order_debug.log")
    }

    private static let timeFormatter: DateFormatter = {
        let f = DateFormatter(); f.dateFormat = "MM-dd HH:mm:ss.SSS"; return f
    }()

    func setVerbose(_ on: Bool) { lock.lock(); isVerbose = on; lock.unlock() }

    /// DebugLog.log：一条普通日志（详细模式下全文，简洁模式下裁剪）
    func log(_ tag: String, _ message: String) {
        let text = clipBrief(message)
        append(tag: tag, text: text)
    }

    /// DebugLog.logBrief：同内容折叠（LogThrottle.decide）
    func logBrief(_ tag: String, brief: String, full: String, key: String? = nil) {
        let text = clipBrief(brief)
        let k = key ?? tag
        lock.lock()
        let now = Int64(Date().timeIntervalSince1970 * 1000)
        let verdict = LogThrottle.decide(prev: briefStates[k], nowMs: now, message: text, windowMs: Self.repeatWindowMs)
        briefStates[k] = verdict.next
        let out = verdict.lines
        lock.unlock()
        for line in out { append(tag: tag, text: line) }
        if isVerbose { append(tag: tag, text: full) }
    }

    private func append(tag: String, text: String) {
        let line = "[\(Self.timeFormatter.string(from: Date()))] [\(tag)] \(text)"
        lock.lock()
        lines.append(line)
        if lines.count > 500 { lines.removeFirst(lines.count - 500) }
        if let url = fileURL, let data = (line + "\n").data(using: .utf8) {
            if let h = try? FileHandle(forWritingTo: url) {
                h.seekToEndOfFile(); h.write(data); try? h.close()
            } else {
                try? data.write(to: url)
            }
        }
        lock.unlock()
    }

    private func clipBrief(_ message: String, max: Int = 200) -> String {
        if message.count <= max { return message }
        return String(message.prefix(max))
    }

    func clear() { lock.lock(); lines = []; lock.unlock() }
}

/// 逐行移植自 Android LogThrottle.kt
enum LogThrottle {
    struct State {
        let message: String
        let atMs: Int64
        let repeats: Int
    }
    struct Verdict {
        let lines: [String]
        let next: State
    }

    static func decide(prev: State?, nowMs: Int64, message: String, windowMs: Int64) -> Verdict {
        guard let p = prev else {
            return Verdict(lines: [message], next: State(message: message, atMs: nowMs, repeats: 0))
        }
        if p.message != message {
            var lines: [String] = []
            if p.repeats > 0 {
                lines.append("上一条摘要（\(clip(p.message))）又重复了 \(p.repeats) 次，现已变化")
            }
            lines.append(message)
            return Verdict(lines: lines, next: State(message: message, atMs: nowMs, repeats: 0))
        }
        let spanned = nowMs - p.atMs
        if windowMs > 0 && spanned < windowMs {
            return Verdict(lines: [], next: State(message: p.message, atMs: p.atMs, repeats: p.repeats + 1))
        }
        let repeats = p.repeats + 1
        return Verdict(lines: ["\(message)（同前 ×\(repeats)，已持续 \(spanned)ms）"],
                       next: State(message: message, atMs: nowMs, repeats: 0))
    }

    private static func clip(_ message: String, max: Int = 60) -> String {
        message.count <= max ? message : String(message.prefix(max))
    }
}
