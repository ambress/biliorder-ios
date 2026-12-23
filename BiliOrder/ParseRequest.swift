//
//  ParseRequest.swift  —  抓包原文解析（移植 Android OrderFragment.parseRequest / PresaleFragment.parsePresaleRequest / MonitorFragment）
//

import Foundation

struct ParsedCredentials {
    var accessKey: String = ""
    var ticket: String = ""
    var mid: String = ""
    var sessionId: String = "82ff13fa"
    var bodyTemplate: String = ""
    var distId: Int64 = 0
    var source: String = "bilibiliapp"
    var msource: String = "bilibiliapp"
    var headers: [String: String] = [:]
}

enum ParseRequest {

    static func isHeaderName(_ name: String) -> Bool {
        if name.isEmpty || name.contains(":") { return false }
        return name.unicodeScalars.allSatisfy { $0.value >= 0x21 && $0.value <= 0x7e }
    }

    static func header(_ lines: [String], _ name: String) -> String? {
        let lower = name.lowercased()
        for line in lines {
            let idx = line.firstIndex(of: ":")
            guard let i = idx else { continue }
            let key = line[..<i].trimmingCharacters(in: .whitespaces)
            if !key.isEmpty && isHeaderName(key) && key.lowercased() == lower {
                return line[line.index(after: i)...].trimmingCharacters(in: .whitespaces)
            }
        }
        return nil
    }

    static func query(_ url: String, _ name: String) -> String? {
        guard let q = url.firstIndex(of: "?") else { return nil }
        let qs = url[url.index(after: q)...]
        for pair in qs.split(separator: "&") {
            let kv = pair.split(separator: "=", maxSplits: 1)
            if kv.count == 2, String(kv[0]) == name { return String(kv[1]) }
        }
        return nil
    }

    static func splitRaw(_ raw: String) -> (headerPart: String, body: String) {
        if let r = raw.range(of: "\r\n\r\n") {
            return (String(raw[..<r.lowerBound]), String(raw[r.upperBound...]).trimmingCharacters(in: .whitespacesAndNewlines))
        }
        if let r = raw.range(of: "\n\n") {
            return (String(raw[..<r.lowerBound]), String(raw[r.upperBound...]).trimmingCharacters(in: .whitespacesAndNewlines))
        }
        return (raw, "")
    }

    static func collectHeaders(_ lines: [String]) -> [String: String] {
        var out: [String: String] = [:]
        for line in lines.dropFirst() {
            guard let idx = line.firstIndex(of: ":") else { continue }
            let key = line[..<idx].trimmingCharacters(in: .whitespaces)
            if key.isEmpty || !isHeaderName(key) { continue }
            let low = key.lowercased()
            if low == "host" || low == "content-length" { continue }
            out[key] = line[line.index(after: idx)...].trimmingCharacters(in: .whitespaces)
        }
        return out
    }

    /// 下单页：必须有 body（bodyTemplate）
    static func parseOrder(_ raw: String) -> ParsedCredentials? {
        let (headerPart, body) = splitRaw(raw)
        guard !body.isEmpty else { return nil }
        let lines = headerPart.components(separatedBy: CharacterSet.newlines)
        guard let requestLine = lines.first, !requestLine.isEmpty else { return nil }
        let parts = requestLine.split(separator: " ").map(String.init)
        guard parts.count >= 2 else { return nil }
        guard let ak = query(parts[1], "access_key") else { return nil }
        guard let tk = header(lines, "x-bili-ticket") else { return nil }
        guard let mid = header(lines, "x-bili-mid") else { return nil }
        var c = ParsedCredentials()
        c.accessKey = ak
        c.ticket = tk
        c.mid = mid
        c.sessionId = header(lines, "session_id") ?? "82ff13fa"
        c.bodyTemplate = body
        c.headers = collectHeaders(lines)
        if let data = body.data(using: .utf8),
           let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
            c.distId = (obj["distId"] as? NSNumber)?.int64Value ?? 0
            let src = (obj["source"] as? String) ?? "bilibiliapp"
            c.source = src.isEmpty ? "bilibiliapp" : src
            c.msource = c.source
        }
        return c
    }

    /// 预售页：body 可选（没有 body 也能用凭证）
    static func parsePresale(_ raw: String) -> ParsedCredentials? {
        let (headerPart, body) = splitRaw(raw)
        let lines = headerPart.components(separatedBy: CharacterSet.newlines)
        guard let requestLine = lines.first?.trimmingCharacters(in: .whitespaces), !requestLine.isEmpty else { return nil }
        let parts = requestLine.split(separator: " ").map(String.init)
        guard parts.count >= 2, let ak = query(parts[1], "access_key") else { return nil }
        guard let tk = header(lines, "x-bili-ticket") else { return nil }
        guard let mid = header(lines, "x-bili-mid") else { return nil }
        var c = ParsedCredentials()
        c.accessKey = ak
        c.ticket = tk
        c.mid = mid
        c.sessionId = header(lines, "session_id") ?? "82ff13fa"
        c.headers = collectHeaders(lines)
        if !body.isEmpty,
           let data = body.data(using: .utf8),
           let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
            c.distId = (obj["distId"] as? NSNumber)?.int64Value ?? 0
            let src = (obj["source"] as? String) ?? "bilibiliapp"
            c.source = src.isEmpty ? "bilibiliapp" : src
            c.msource = c.source
        }
        return c
    }

    /// 监控页：只要 accessKey / ticket / mid / sessionId
    static func parseFav(_ raw: String) -> (accessKey: String, ticket: String, mid: String, sessionId: String)? {
        let lines = raw.components(separatedBy: CharacterSet.newlines)
        guard let requestLine = lines.first else { return nil }
        let parts = requestLine.split(separator: " ").map(String.init)
        guard parts.count >= 2, let ak = query(parts[1], "access_key") else { return nil }
        guard let tk = header(lines, "x-bili-ticket") else { return nil }
        guard let mid = header(lines, "x-bili-mid") else { return nil }
        let sid = header(lines, "session_id") ?? "82ff13fa"
        return (ak, tk, mid, sid)
    }
}
