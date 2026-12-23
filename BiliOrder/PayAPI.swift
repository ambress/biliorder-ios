//
//  PayAPI.swift
//  支付域：POST pay.bilibili.com/payplatform/pay/pay，拿 payChannelParam（支付宝 orderString）。
//  移植自 Android PayHelper：body = 下单响应 data.payInfo 原样 + 8 个固定追加字段，
//  body 里的 sign 是服务端下发的，客户端不再另签。
//

import Foundation

final class PayAPI {

    static let payURL = "https://pay.bilibili.com/payplatform/pay/pay"
    static let queryChannelURL = "https://pay.bilibili.com/payplatform/pay/queryChannelList"

    static let payFixed: [String: String] = [
        "appkey": "1d8b6e7d45233436",
        "build": "9090300",
        "c_locale": "zh-Hans_CN",
        "channel": "alifenfa",
        "disable_rcmd": "0",
        "mobi_app": "android",
        "platform": "android",
        "s_locale": "zh-Hans_CN",
        "statistics": Signer.statistics
    ]

    static let payUA = "Mozilla/5.0 BiliDroid/9.9.0 (bbcallen@gmail.com) 9.9.0 os/android model/PHK110 mobi_app/android build/9090300 channel/alifenfa innerVer/9090310 osVer/15 network/1"

    let profile = DeviceProfile()
    let session: URLSession

    init() {
        let cfg = URLSessionConfiguration.default
        cfg.httpMaximumConnectionsPerHost = 2
        cfg.timeoutIntervalForRequest = 12
        self.session = URLSession(configuration: cfg)
    }

    private func payURL(accessKey: String, ts: Int) -> URL {
        var p = PayAPI.payFixed
        p["access_key"] = accessKey
        p["ts"] = String(ts)
        let raw = p.keys.sorted().map { "\($0)=\(p[$0]!)" }.joined(separator: "&")
        let sign = Signer.md5(raw + Signer.appSec)
        return URL(string: PayAPI.payURL + "?" + raw + "&sign=" + sign)!
    }

    private func channelURL(accessKey: String, ts: Int) -> URL {
        let s = payURL(accessKey: accessKey, ts: ts).absoluteString
        return URL(string: s.replacingOccurrences(of: PayAPI.payURL, with: PayAPI.queryChannelURL))!
    }

    private func payHeaders(mid: String, ticket: String, sessionId: String) -> [String: String] {
        var h = OrderAPI().headers(mid: mid, ticket: ticket)
        h["user-agent"] = PayAPI.payUA
        h["x-bili-trace-id"] = DeviceIdentity.traceId()
        h["session_id"] = sessionId
        return h
    }

    /// body = payInfo 原样 + 8 个固定字段（与 Android buildPayBody 逐字段一致）
    private func buildPayBody(payInfoJson: String, accessKey: String) throws -> Data {
        guard var obj = try JSONSerialization.jsonObject(with: Data(payInfoJson.utf8)) as? [String: Any] else {
            throw NSError(domain: "pay", code: -1, userInfo: [NSLocalizedDescriptionKey: "payInfo 不是 JSON 对象"])
        }
        obj["cashierTheme"] = 1
        obj["accessKey"] = accessKey
        obj["sdkVersion"] = "1.5.6"
        obj["network"] = "unknown"
        obj["appName"] = "tv.danmaku.bili"
        obj["appVersion"] = 9090300
        obj["extField"] = "{\"naAliPreSign\":-1}"
        obj["device"] = "ANDROID"
        return try JSONSerialization.data(withJSONObject: obj, options: [])
    }

    private func post(_ url: URL, body: Data, headers: [String: String]) async throws -> (Int, Data) {
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        for (k, v) in headers { req.setValue(v, forHTTPHeaderField: k) }
        req.httpBody = body
        let (data, resp) = try await session.data(for: req)
        return ((resp as? HTTPURLResponse)?.statusCode ?? -1, data)
    }

    /// 提交 pay/pay；返回 (payChannelParam, 错误信息)
    func pay(payInfo: String, accessKey: String, mid: String, ticket: String, sessionId: String) async -> (String, String) {
        do {
            let body = try buildPayBody(payInfoJson: payInfo, accessKey: accessKey)
            let url = payURL(accessKey: accessKey, ts: Int(Date().timeIntervalSince1970))
            let (code, data) = try await post(url, body: body, headers: payHeaders(mid: mid, ticket: ticket, sessionId: sessionId))
            let text = String(data: data, encoding: .utf8) ?? ""
            guard let json = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
                return ("", "http=\(code) 非 JSON：\(text.prefix(80))")
            }
            let d = (json["data"] as? [String: Any]) ?? [:]
            if let p = d["payChannelParam"] as? String, !p.isEmpty { return (p, "") }
            // 渠道不支持自愈：8004010014 / 8004120003
            let errno = (json["errno"] as? Int) ?? (json["code"] as? Int) ?? 0
            if errno == 8004010014 || errno == 8004120003 {
                if let ch = await queryChannel(payInfo: payInfo, accessKey: accessKey, mid: mid, ticket: ticket, sessionId: sessionId) {
                    if let patched = try? switchChannel(payInfoJson: payInfo, channelId: ch.0, realChannel: ch.1),
                       let body2 = try? buildPayBody(payInfoJson: patched, accessKey: accessKey) {
                        let (_, data2) = try await post(url, body: body2, headers: payHeaders(mid: mid, ticket: ticket, sessionId: sessionId))
                        if let j2 = try JSONSerialization.jsonObject(with: data2) as? [String: Any],
                           let d2 = j2["data"] as? [String: Any],
                           let p2 = d2["payChannelParam"] as? String, !p2.isEmpty {
                            return (p2, "")
                        }
                    }
                }
            }
            let msg = (json["msg"] as? String) ?? (json["showMsg"] as? String) ?? (json["message"] as? String) ?? "未知支付错误"
            return ("", "errno=\(errno) \(msg)")
        } catch {
            return ("", "支付异常：\(error.localizedDescription)")
        }
    }

    private func switchChannel(payInfoJson: String, channelId: Int, realChannel: String) throws -> String {
        var obj = try JSONSerialization.jsonObject(with: Data(payInfoJson.utf8)) as! [String: Any]
        obj["payChannel"] = "alipay"
        obj["payChannelId"] = channelId
        obj["realChannel"] = realChannel
        let d = try JSONSerialization.data(withJSONObject: obj)
        return String(data: d, encoding: .utf8) ?? payInfoJson
    }

    /// 问服务端这个账号这套订单支持哪些支付宝渠道
    private func queryChannel(payInfo: String, accessKey: String, mid: String, ticket: String, sessionId: String) async -> (Int, String)? {
        do {
            let body = try buildPayBody(payInfoJson: payInfo, accessKey: accessKey)
            let url = channelURL(accessKey: accessKey, ts: Int(Date().timeIntervalSince1970))
            let (_, data) = try await post(url, body: body, headers: payHeaders(mid: mid, ticket: ticket, sessionId: sessionId))
            guard let json = try JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let d = json["data"] as? [String: Any] else { return nil }
            let groups = ["displayChannels", "foldChannels"]
            for g in groups {
                if let arr = d[g] as? [[String: Any]] {
                    for ch in arr {
                        let rc = (ch["realChannel"] as? String) ?? ""
                        let pc = (ch["payChannel"] as? String) ?? ""
                        if rc.contains("alipay") || pc.contains("alipay") {
                            if let id = ch["payChannelId"] as? Int, !rc.isEmpty { return (id, rc) }
                        }
                    }
                }
            }
            return nil
        } catch {
            return nil
        }
    }
}
