//
//  ParseRequest.swift  —  从抓包原文里解析凭证（access_key / ticket / mid / session_id / distId）
//

import Foundation

enum ParseRequest {
    static func header(_ lines: [String], _ name: String) -> String? {
        let lower = name.lowercased()
        for line in lines {
            if let i = line.firstIndex(of: ":") {
                let k = line[..<i].trimmingCharacters(in: .whitespaces).lowercased()
                if k == lower { return line[line.index(after: i)...].trimmingCharacters(in: .whitespaces) }
            }
        }
        return nil
    }

    static func query(_ url: String, _ name: String) -> String? {
        guard let q = url.firstIndex(of: "?") else { return nil }
        let qs = url[url.index(after: q)...]
        for kv in qs.split(separator: "&") {
            let p = kv.split(separator: "=", maxSplits: 1)
            if p.count == 2, String(p[0]) == name { return String(p[1]) }
        }
        return nil
    }

    static func parse(_ raw: String) -> ParsedCredentials? {
        let lines = raw.components(separatedBy: CharacterSet.newlines).map { $0.trimmingCharacters(in: .whitespaces) }
        guard let first = lines.first(where: { !$0.isEmpty }) else { return nil }
        let parts = first.split(separator: " ").map(String.init)
        guard parts.count >= 2 else { return nil }
        guard let ak = query(parts[1], "access_key") else { return nil }
        var c = ParsedCredentials()
        c.accessKey = ak
        c.ticket = header(lines, "x-bili-ticket") ?? ""
        c.mid = header(lines, "x-bili-mid") ?? ""
        c.sessionId = header(lines, "session_id") ?? ""
        // distId 在 body 里
        if let bodyIdx = lines.firstIndex(where: { $0.hasPrefix("{") }) {
            let body = lines[bodyIdx...].joined(separator: "\n")
            if let r = body.range(of: "\"distId\"\\s*:\\s*\"?(\\d+)", options: .regularExpression) {
                let s = String(body[r])
                if let col = s.range(of: ":") {
                    c.distId = s[col.upperBound...].trimmingCharacters(in: CharacterSet(charactersIn: "\" "))
                }
            }
        }
        return c
    }
}
