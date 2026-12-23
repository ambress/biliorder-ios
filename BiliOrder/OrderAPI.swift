//
//  OrderAPI.swift
//  网络层：confirm / create / 商品详情 / 收藏夹。
//  请求头全部本地算（DeviceIdentity + Signer），凭证只作为入参。
//

import Foundation

struct ConfirmResult {
    var success: Bool
    var signInfo: String
    var couponCodeId: String
    var notifyPhone: String
    var message: String
}

struct OrderResult {
    var success: Bool
    var orderId: String
    var orderIds: [String]
    var message: String
    var payInfo: String
    var payChannelParam: String
}

final class OrderAPI {

    static let confirmURL = "https://mall.bilibili.com/mall-c/order/confirm/base"
    static let createURL  = "https://mall.bilibili.com/mall-c/cart/na/shopOrderCreate"
    static let detailURL  = "https://mall.bilibili.com/mall-search-items/items/merchant/info"
    static let favURL     = "https://mall.bilibili.com/mall-c-search/fav/items"

    let profile: DeviceProfile
    let session: URLSession
    let sessionId: String
    let lastMallSessionId: String = UUID().uuidString

    init(profile: DeviceProfile = DeviceProfile(), sessionId: String? = nil) {
        self.profile = profile
        self.sessionId = sessionId ?? DeviceIdentity.sessionId(profile)
        let cfg = URLSessionConfiguration.default
        cfg.httpMaximumConnectionsPerHost = 2
        cfg.timeoutIntervalForRequest = 10
        cfg.timeoutIntervalForResource = 15
        cfg.httpShouldUsePipelining = true
        self.session = URLSession(configuration: cfg)
    }

    // ---------------------------------------------------------------- 头
    func headers(mid: String, ticket: String, withCookie: Bool = false) -> [String: String] {
        let p = profile
        var h: [String: String] = [
            "accept": "*/*",
            "app-key": "android64",
            "bili-http-engine": "ignet",
            "buildid": p.build,
            "buvid": DeviceIdentity.buvid(p),
            "clocale": p.locale,
            "content-type": "application/json; charset=utf-8",
            "devicefingerprint": DeviceIdentity.deviceFingerprint(p.fingerprintRaw),
            "env": "prod",
            "fp_local": DeviceIdentity.fp(p, salt: "local"),
            "fp_remote": DeviceIdentity.fp(p, salt: "remote"),
            "guestid": DeviceIdentity.guestId(p),
            "local_buvid": DeviceIdentity.localBuvid(p),
            "magent": DeviceIdentity.magent(p),
            "session_id": sessionId,
            "slocale": p.locale,
            "user-agent": DeviceIdentity.userAgent(p, mall: true),
            "x-bili-aurora-eid": DeviceIdentity.auroraEid(p),
            "x-bili-locale-bin": DeviceIdentity.localeBin(p),
            "x-bili-metadata-ip-region": p.region,
            "x-bili-metadata-legal-region": p.region,
            "x-bili-mid": mid,
            "x-bili-network-bin": DeviceIdentity.networkBin(p),
            "x-bili-redirect": "1",
            "x-bili-ticket": ticket,
            "x-bili-trace-id": DeviceIdentity.traceId(),
            "x-mall-client-session-id": lastMallSessionId
        ]
        if withCookie {
            h["cookie"] = "buvid3=\(DeviceIdentity.buvid3(p)); buvid4=\(DeviceIdentity.buvid4(p)); buvid_fp=\(DeviceIdentity.buvidFp(p)); b_nut=\(Int(Date().timeIntervalSince1970))"
        }
        return h
    }

    // ---------------------------------------------------------------- 收藏夹（监控页用）
    func favorites(accessKey: String, mid: String, ticket: String, pageNum: Int = 1, pageSize: Int = 20) async -> [String] {
        let body: [String: Any] = ["network": "WiFi", "pageNum": pageNum, "pageSize": pageSize]
        do {
            let url = Signer.url(OrderAPI.favURL, accessKey: accessKey)
            let (code, data) = try await postJSON(url, body: body, headers: headers(mid: mid, ticket: ticket))
            guard code == 200,
                  let json = try JSONSerialization.jsonObject(with: data) as? [String: Any],
                  (json["success"] as? Bool) == true,
                  let d = json["data"] as? [String: Any],
                  let vo = d["vo"] as? [String: Any],
                  let list = vo["list"] as? [[String: Any]] else { return [] }
            return list.map { o in
                let title = (o["title"] as? String) ?? ""
                let id = o["itemsId"].map { String(describing: $0) } ?? ""
                let priceDesc = (o["priceDesc"] as? [String])?.first ?? ""
                return "\(id)  \(title)  \(priceDesc)"
            }
        } catch {
            return []
        }
    }

    // ---------------------------------------------------------------- 请求
    private func postJSON(_ url: URL, body: [String: Any], headers: [String: String]) async throws -> (Int, Data) {
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        for (k, v) in headers { req.setValue(v, forHTTPHeaderField: k) }
        req.httpBody = try JSONSerialization.data(withJSONObject: body, options: [])
        let (data, resp) = try await session.data(for: req)
        let code = (resp as? HTTPURLResponse)?.statusCode ?? -1
        return (code, data)
    }

    private func parseError(_ code: Int, _ data: Data) -> String {
        let text = String(data: data, encoding: .utf8) ?? ""
        if text.trimmingCharacters(in: .whitespacesAndNewlines).hasPrefix("{") { return text }
        switch code {
        case 412: return "http=412 被风控拦下(412)：放慢节拍，或重新抓包换 ticket 后再试"
        case 403: return "http=403 被拒绝(403)：凭证/ticket 可能已失效"
        case 429: return "http=429 被限流(429)：服务端请求过多"
        default: return "http=\(code) 响应不是 JSON｜" + String(text.prefix(60))
        }
    }

    // ---------------------------------------------------------------- 确认订单
    func confirm(itemsId: Int64, skuId: Int64, amount: String,
                 accessKey: String, mid: String, ticket: String) async -> ConfirmResult {
        let total = String(format: "%.2f", Double(amount) ?? 0)
        let body: [String: Any] = [
            "activityInfo": ["activityId": 0, "type": 0],
            "cartOrderType": "1",
            "cartTotalMoneyAll": total,
            "deviceInfo": profile.model,
            "deviceType": "3",
            "from": "",
            "items": [[
                "activityPrice": "", "cartId": 0, "frontPrice": "0",
                "itemsId": itemsId, "preDepositPrice": "0",
                "price": amount, "shopId": 0, "skuId": skuId, "skuNum": 1
            ]],
            "itemsInfo": [:] as [String: Any],
            "msource": "bilibiliapp",
            "newOrderInfo": 2,
            "payTotalMoneyAll": total,
            "sdkVersion": "1.5.6",
            "secKill": 0,
            "source": "bilibiliapp",
            "trackParam": ["mSource": "bilibiliapp"],
            "track_id": ""
        ]
        do {
            let url = Signer.url(OrderAPI.confirmURL, accessKey: accessKey)
            let (code, data) = try await postJSON(url, body: body, headers: headers(mid: mid, ticket: ticket))
            if code != 200 || !(String(data: data, encoding: .utf8) ?? "").hasPrefix("{") {
                return ConfirmResult(success: false, signInfo: "", couponCodeId: "", notifyPhone: "", message: parseError(code, data))
            }
            guard let json = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
                return ConfirmResult(success: false, signInfo: "", couponCodeId: "", notifyPhone: "", message: "JSON 解析失败")
            }
            let ok = (json["success"] as? Bool) ?? false
            let d = (json["data"] as? [String: Any]) ?? [:]
            var signInfo = ""
            if let s = d["signInfo"] as? String { signInfo = s }
            else if let o = d["signInfo"] as? [String: Any], let data = try? JSONSerialization.data(withJSONObject: o) {
                signInfo = String(data: data, encoding: .utf8) ?? ""
            }
            let coupon = (d["couponCodeId"] as? String) ?? ""
            let phone = (d["notifyPhone"] as? String) ?? ""
            return ConfirmResult(success: ok, signInfo: signInfo, couponCodeId: coupon, notifyPhone: phone,
                                 message: (json["message"] as? String) ?? "")
        } catch {
            return ConfirmResult(success: false, signInfo: "", couponCodeId: "", notifyPhone: "", message: "网络异常：\(error.localizedDescription)")
        }
    }

    // ---------------------------------------------------------------- 下单
    func create(itemsId: Int64, skuId: Int64, amount: String, signInfo: String, couponCodeId: String,
                accessKey: String, mid: String, ticket: String, distId: Int, notifyPhone: String = "") async -> OrderResult {
        let body: [String: Any] = [
            "buyerId": 0, "cartOrderType": "", "dcepBankCode": "",
            "deviceInfo": profile.model, "deviceType": "3",
            "distId": distId, "from": "", "notifyPhone": notifyPhone,
            "orders": [[
                "shopId": 0, "merchantId": "0",
                "items": [[
                    "itemsId": String(itemsId), "shopId": "2233", "cartId": "0",
                    "skuId": String(skuId), "amount": amount, "skuNum": 1,
                    "frontAmount": "0", "preDepositAmount": "",
                    "activityInfos": [] as [Any], "resourceType": 0,
                    "resourceId": 0, "merchantId": "0"
                ]],
                "couponCodeId": couponCodeId.isEmpty ? "-1" : couponCodeId
            ]],
            "payChannel": "alipay", "payChannelId": 10109, "realChannel": "open_alipay_quickpay",
            "sdkVersion": "1.5.6", "secKill": 0, "shopIsNotice": 0,
            "signInfo": signInfo, "source": "bilibiliapp",
            "subsidyIsSelected": -1, "supportQuickPay": "0", "term": -1, "track_id": ""
        ]
        do {
            let url = Signer.url(OrderAPI.createURL, accessKey: accessKey)
            let (code, data) = try await postJSON(url, body: body, headers: headers(mid: mid, ticket: ticket))
            if code != 200 || !(String(data: data, encoding: .utf8) ?? "").hasPrefix("{") {
                return OrderResult(success: false, orderId: "", orderIds: [], message: parseError(code, data), payInfo: "", payChannelParam: "")
            }
            guard let json = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
                return OrderResult(success: false, orderId: "", orderIds: [], message: "JSON 解析失败", payInfo: "", payChannelParam: "")
            }
            let d = (json["data"] as? [String: Any]) ?? [:]
            var ids: [String] = []
            if let list = d["orderList"] as? [Any] {
                for x in list { ids.append(String(describing: x)) }
            }
            var payInfo = ""
            if let s = d["payInfo"] as? String { payInfo = s }
            else if let o = d["payInfo"] as? [String: Any], let dat = try? JSONSerialization.data(withJSONObject: o) {
                payInfo = String(data: dat, encoding: .utf8) ?? ""
            }
            let pcp = (d["payChannelParam"] as? String) ?? ""
            return OrderResult(success: (json["success"] as? Bool) ?? false,
                               orderId: ids.first ?? "", orderIds: ids,
                               message: (json["message"] as? String) ?? "",
                               payInfo: payInfo, payChannelParam: pcp)
        } catch {
            return OrderResult(success: false, orderId: "", orderIds: [], message: "网络异常：\(error.localizedDescription)", payInfo: "", payChannelParam: "")
        }
    }
}
