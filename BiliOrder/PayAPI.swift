//
//  PayAPI.swift  —  Android PayHelper.kt 的移植（pay/pay 取串 + 渠道自愈 + payzone）
//

import Foundation

final class PayAPI {

    static let payURL = "https://pay.bilibili.com/payplatform/pay/pay"
    static let queryChannelURL = "https://pay.bilibili.com/payplatform/pay/queryChannelList"
    static let APP_KEY = "1d8b6e7d45233436"
    static let APP_SECRET = "560c52ccd288fed045859ed18bffd973"
    static let STATISTICS = "%7B%22appId%22%3A1%2C%22platform%22%3A3%2C%22version%22%3A%229.9.0%22%2C%22abtest%22%3A%22%22%7D"
    static let BUILD_ID = "9090300"
    static let APP_NAME = "tv.danmaku.bili"
    static let MERCHANT_SDK_VERSION = "1.5.6"
    static let PAY_UA = "Mozilla/5.0 BiliDroid/9.9.0 (bbcallen@gmail.com) 9.9.0 os/android model/PHK110 mobi_app/android build/9090300 channel/alifenfa innerVer/9090310 osVer/15 network/1"

    static let PAY_FIXED: [String: String] = [
        "appkey": APP_KEY,
        "build": BUILD_ID,
        "c_locale": "zh-Hans_CN",
        "channel": "alifenfa",
        "disable_rcmd": "0",
        "mobi_app": "android",
        "platform": "android",
        "s_locale": "zh-Hans_CN",
        "statistics": STATISTICS
    ]

    /// pay 域专属默认头（与 mall 域不同的几个）
    static let PAY_DEFAULT_HEADERS: [String: String] = [
        "accept": "*/*",
        "app-key": "android64",
        "bili-http-engine": "ignet",
        "buildid": BUILD_ID,
        "buvid": "XX26F6D2EAC3F85236916F08229F256529210",
        "clocale": "zh-Hans_CN",
        "slocale": "zh-Hans_CN",
        "content-type": "application/json",
        "devicefingerprint": "7073feacb7d954f9ee5325618eb5a80c",
        "env": "prod",
        "fp_local": "309d30f3aadff1ea3dd9855c647b063320261003112333d813bc7d5454afbf5d",
        "fp_remote": "309d30f3aadff1ea3dd9855c647b06332025112419585792cda0b7adaf9572be",
        "guestid": "26886963288489",
        "user-agent": PAY_UA,
        "x-bili-aurora-eid": "U1YCQlQHDlgD",
        "x-bili-locale-bin": "Cg4KAnpoEgRIYW5zGgJDThIICgJ6aBoCQ04iDUFzaWEvU2hhbmdoYWkqBiswODowMA==",
        "x-bili-metadata-ip-region": "CN",
        "x-bili-metadata-legal-region": "CN",
        "x-bili-network-bin": "CAIaBTQ2MDAxIAQqBQ0AAIA/",
        "x-bili-redirect": "1"
    ]

    static let PAY_HEADERS_TO_REMOVE = ["Host", "content-length", "Content-Length", "accept-encoding", "Accept-Encoding"]

    private let session: URLSession

    init() {
        let cfg = URLSessionConfiguration.default
        cfg.timeoutIntervalForRequest = 15
        cfg.timeoutIntervalForResource = 20
        self.session = URLSession(configuration: cfg)
    }

    // ---------------------------------------------------------------- URL / body / headers
    static func payUrl(accessKey: String, ts: String, base: String = PayAPI.payURL) -> URL {
        var p = PAY_FIXED
        p["access_key"] = accessKey
        p["ts"] = ts
        let sortedStr = p.keys.sorted().map { "\($0)=\(p[$0] ?? "")" }.joined(separator: "&")
        let sign = Signer.md5(sortedStr + APP_SECRET)
        return URL(string: base + "?" + sortedStr + "&sign=" + sign)!
    }

    static func payBodyJson(payInfoJson: String, accessKey: String) -> String {
        guard let data = payInfoJson.data(using: .utf8),
              var obj = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else {
            return payInfoJson
        }
        obj["cashierTheme"] = 1
        obj["accessKey"] = accessKey
        obj["sdkVersion"] = MERCHANT_SDK_VERSION
        obj["network"] = "unknown"
        obj["appName"] = APP_NAME
        obj["appVersion"] = 9090300
        obj["extField"] = "{\"naAliPreSign\":-1}"
        obj["device"] = "ANDROID"
        if let d = try? JSONSerialization.data(withJSONObject: obj) {
            return String(data: d, encoding: .utf8) ?? payInfoJson
        }
        return payInfoJson
    }

    static func payHeaders(ticket: String, mid: String, sessionId: String, usePresale: Bool) -> [String: String] {
        var headers: [String: String] = OrderAPI.buildHeaders(usePresale: usePresale)
        for (k, v) in PAY_DEFAULT_HEADERS { headers[k] = v }
        for k in PAY_HEADERS_TO_REMOVE { headers.removeValue(forKey: k) }
        headers["x-bili-ticket"] = ticket
        headers["x-bili-mid"] = mid
        headers["session_id"] = sessionId
        headers["x-bili-trace-id"] = OrderAPI.traceId16() + ":" + OrderAPI.traceId16() + ":0:0"
        return headers
    }

    // ---------------------------------------------------------------- 取支付串
    /// 返回 (payChannelParam, txId, 错误消息)
    func preparePayChannelParam(payInfoJson: String, accessKey: String, ticket: String, mid: String,
                                sessionId: String, usePresale: Bool) async -> (String, String, String) {
        if payInfoJson.isEmpty { return ("", "", "下单响应未带 payInfo，无法发起支付") }
        var lastMessage = ""
        var bodyOverride: String? = nil

        for attempt in 0..<2 {
            do {
                let ts = String(Int(Date().timeIntervalSince1970))
                let url = PayAPI.payUrl(accessKey: accessKey, ts: ts)
                let bodyStr = bodyOverride ?? PayAPI.payBodyJson(payInfoJson: payInfoJson, accessKey: accessKey)
                var req = URLRequest(url: url)
                req.httpMethod = "POST"
                let headers = PayAPI.payHeaders(ticket: ticket, mid: mid, sessionId: sessionId, usePresale: usePresale)
                for (k, v) in headers where OrderAPI.isValidHeaderName(k) && OrderAPI.isValidHeaderValue(v) {
                    req.setValue(v, forHTTPHeaderField: k)
                }
                if !Store.shared.payzone.isEmpty {
                    req.setValue("payzone=\(Store.shared.payzone)", forHTTPHeaderField: "Cookie")
                }
                req.httpBody = bodyStr.data(using: .utf8)
                let (data, resp) = try await session.data(for: req)
                let http = resp as? HTTPURLResponse
                let text = String(data: data, encoding: .utf8) ?? ""
                // 记录 payzone（Set-Cookie）
                if let all = http?.allHeaderFields as? [String: String] {
                    for (k, v) in all where k.lowercased() == "set-cookie" && v.contains("payzone=") {
                        if let r = v.range(of: "payzone=") {
                            let tail = v[r.upperBound...]
                            let val = tail.split(separator: ";").first.map(String.init) ?? ""
                            if !val.isEmpty { Store.shared.payzone = val }
                        }
                    }
                }
                guard let json = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
                    lastMessage = "响应不是 JSON：" + String(text.prefix(200))
                    continue
                }
                let d = (json["data"] as? [String: Any]) ?? [:]
                let param = (d["payChannelParam"] as? String) ?? ""
                if !param.isEmpty {
                    return (param, (d["txId"] as? String) ?? "", "")
                }
                lastMessage = "HTTP \(http?.statusCode ?? -1) " + PayAPI.describePayError(json)
                if bodyOverride == nil, PayAPI.isChannelError(json) {
                    if let ch = await querySupportedAlipayChannel(payBody: bodyStr, accessKey: accessKey,
                                                                  ticket: ticket, mid: mid,
                                                                  sessionId: sessionId, usePresale: usePresale) {
                        bodyOverride = PayAPI.switchPayChannel(bodyStr, payChannelId: ch.0, realChannel: ch.1)
                        lastMessage += " → 渠道自愈：payChannelId=\(ch.0) realChannel=\(ch.1)"
                    }
                }
            } catch {
                lastMessage = "请求异常：\(error.localizedDescription)"
            }
        }
        return ("", "", lastMessage)
    }

    // ---------------------------------------------------------------- 渠道自愈
    static func isChannelError(_ json: [String: Any]) -> Bool {
        let v = (json["errno"] as? NSNumber)?.int64Value ?? ((json["code"] as? NSNumber)?.int64Value ?? 0)
        return v == 8004010014 || v == 8004120003
    }

    static func describePayError(_ json: [String: Any]) -> String {
        var parts: [String] = []
        for k in ["errno", "code"] {
            if json[k] != nil { parts.append("\(k)=\(json[k]!)") }
        }
        for k in ["msg", "message", "showMsg"] {
            if let s = json[k] as? String { parts.append("\(k)=\(s)") }
        }
        return parts.joined(separator: " ")
    }

    static func switchPayChannel(_ payBodyJson: String, payChannelId: String, realChannel: String) -> String {
        guard let data = payBodyJson.data(using: .utf8),
              var obj = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else { return payBodyJson }
        obj["payChannel"] = "alipay"
        obj["payChannelId"] = Int(payChannelId) ?? 0
        obj["realChannel"] = realChannel
        if let d = try? JSONSerialization.data(withJSONObject: obj) {
            return String(data: d, encoding: .utf8) ?? payBodyJson
        }
        return payBodyJson
    }

    static func pickAlipayChannel(_ data: [String: Any]) -> (String, String)? {
        for key in ["displayChannels", "foldChannels"] {
            guard let arr = data[key] as? [[String: Any]] else { continue }
            for c in arr {
                if (c["payChannel"] as? String) != "alipay" { continue }
                let id = (c["payChannelId"] as? NSNumber)?.intValue ?? 0
                let real = (c["realChannel"] as? String) ?? ""
                if id > 0 && !real.isEmpty { return (String(id), real) }
            }
        }
        return nil
    }

    private func querySupportedAlipayChannel(payBody: String, accessKey: String, ticket: String, mid: String,
                                             sessionId: String, usePresale: Bool) async -> (String, String)? {
        do {
            let ts = String(Int(Date().timeIntervalSince1970))
            let url = PayAPI.payUrl(accessKey: accessKey, ts: ts, base: PayAPI.queryChannelURL)
            var req = URLRequest(url: url)
            req.httpMethod = "POST"
            let headers = PayAPI.payHeaders(ticket: ticket, mid: mid, sessionId: sessionId, usePresale: usePresale)
            for (k, v) in headers where OrderAPI.isValidHeaderName(k) && OrderAPI.isValidHeaderValue(v) {
                req.setValue(v, forHTTPHeaderField: k)
            }
            req.httpBody = payBody.data(using: .utf8)
            let (data, _) = try await session.data(for: req)
            guard let json = try JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let d = json["data"] as? [String: Any] else { return nil }
            return PayAPI.pickAlipayChannel(d)
        } catch { return nil }
    }

    // ---------------------------------------------------------------- 连接预热
    private var lastWarmUpAt: TimeInterval = 0
    private var warmUpRunning = false

    func warmUpAsync(force: Bool = false) {
        let now = Date().timeIntervalSince1970
        if !force && now - lastWarmUpAt < 5 * 60 { return }
        if warmUpRunning { return }
        warmUpRunning = true
        lastWarmUpAt = now
        Task {
            let cfg = URLSessionConfiguration.default
            cfg.timeoutIntervalForRequest = 5
            let s = URLSession(configuration: cfg)
            var req = URLRequest(url: URL(string: "https://pay.bilibili.com/")!)
            req.httpMethod = "HEAD"
            _ = try? await s.data(for: req)
            warmUpRunning = false
        }
    }
}
