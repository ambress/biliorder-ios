//
//  Log.swift  —  内存 + 文件双写日志（Android DebugLog 的简化版）
//

import Foundation

final class BLog: ObservableObject {
    static let shared = BLog()
    @Published private(set) var lines: [String] = []

    private let lock = NSLock()
    private var fileURL: URL?

    private init() {
        let dir = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first
        fileURL = dir?.appendingPathComponent("order_debug.log")
    }

    func log(_ tag: String, _ msg: String) {
        let ts = Self.timeFormatter.string(from: Date())
        let line = "[\(ts)] [\(tag)] \(msg)"
        lock.lock()
        lines.append(line)
        if lines.count > 400 { lines.removeFirst(lines.count - 400) }
        if let url = fileURL, let data = (line + "\n").data(using: .utf8) {
            if let h = try? FileHandle(forWritingTo: url) {
                h.seekToEndOfFile(); h.write(data); try? h.close()
            } else {
                try? data.write(to: url)
            }
        }
        lock.unlock()
    }

    func clear() { lock.lock(); lines = []; lock.unlock() }

    private static let timeFormatter: DateFormatter = {
        let f = DateFormatter(); f.dateFormat = "HH:mm:ss.SSS"; return f
    }()
}
