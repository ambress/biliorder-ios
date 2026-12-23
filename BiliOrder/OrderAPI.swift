//
//  OrderAPI.swift  —  网络层：confirm / create / 商品详情 / 分享链接解析 / 收藏夹
//

import Foundation

final class OrderAPI {

    static let confirmURL = "https://mall.bilibili.com/mall-c/order/confirm/base"
    static let createURL  = "https://mall.bilibili.com/mall-c/cart/na/shopOrderCreate"
    static let detailURL  = "https://mall.bilibili.com/mall-search-items/items/merchant/info"
    static let favURL     = "https://mall.bilibili.com/mall-c-search/fav/items"

    let profile: DeviceProfile
    let session: URLSession
    var sessionId: String
    let mallSessionId: String = UUID().uuidString

    let uaWeb = "Mozilla/5.0 (Linux; U; Android 15; zh-cn; PHK110 Build/AP3A.240617.008) AppleWebKit/537.36 (KHTML, like Gecko) Version/4.0 Chrome/115.0.5790.168 Mobile Safari/537.36 HeyTapBrowser/40.9.0.9"

    init(profile: DeviceProfile = DeviceProfile(), sessionId: String = "") {
        self.profile = profile
        self.sessionId = sessionId.isEmpty ? DeviceIdentity.sessionId(profile) : sessionId
        let cfg = URLSessionConfiguration.default
        cfg.httpMaximumConnectionsPerHost = 2
        cfg.timeoutIntervalForRequest = 10
        cfg.timeoutIntervalForResource = 15
        self.session = URLSession(configuration: cfg)
    }

    // ---------------------------------------------------------------- 头
    func headers(mid: String, ticket: String) -> [String: String] {
        let p = profile
        return [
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
            "x-mall-client-session-id": mallSessionId
        ]
    }

    // ---------------------------------------------------------------- 基础
    private func postJSON(_ url: URL, body: [String: Any], headers: [String: String]) async throws -> (Int, Data) {
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        for (k, v) in headers { req.setValue(v, forHTTPHeaderField: k) }
        req.httpBody = try JSONSerialization.data(withJSONObject: body, options: [])
        let (data, resp) = try await session.data(for: req)
        return ((resp as? HTTPURLResponse)?.statusCode ?? -1, data)
    }

    private func nonJsonReason(_ code: Int, _ data: Data) -> String? {
        let text = String(data: data, encoding: .utf8) ?? ""
        if text.trimmingCharacters(in: .whitespacesAndNewlines).hasPrefix("{") { return nil }
        switch code {
        case 412: return "http=412 被风控拦下(412)：放慢节拍，或重新抓包换 ticket 后再试"
        case 403: return "http=403 被拒绝(403)：凭证/ticket 可能已失效"
        case 429: return "http=429 被限流(429)：服务端请求过多"
        default: return "http=\(code) 响应不是 JSON｜" + String(text.prefix(60))
        }
    }

    // ---------------------------------------------------------------- 确认订单（多件）
    func confirm(items: [PresaleItem],
                 accessKey: String, mid: String, ticket: String) async -> ConfirmResult {
        var total = 0.0
        for it in items { total += (Double(it.price) ?? 0) * Double(it.skuNum) }
        let totalStr = String(format: "%.2f", total)
        let body: [String: Any] = [
            "activityInfo": ["activityId": 0, "type": 0],
            "cartOrderType": "1",
            "cartTotalMoneyAll": totalStr,
            "deviceInfo": profile.model,
            "deviceType": "3",
            "from": "",
            "items": items.map { it -> [String: Any] in
                ["activityPrice": "", "cartId": 0, "frontPrice": "0",
                 "itemsId": it.itemsId, "preDepositPrice": "0",
                 "price": it.price, "shopId": 0, "skuId": it.skuId, "skuNum": it.skuNum]
            },
            "itemsInfo": [:] as [String: Any],
            "msource": "bilibiliapp",
            "newOrderInfo": 2,
            "payTotalMoneyAll": totalStr,
            "sdkVersion": "1.5.6",
            "secKill": 0,
            "source": "bilibiliapp",
            "trackParam": ["mSource": "bilibiliapp"],
            "track_id": ""
        ]
        do {
            let url = Signer.url(OrderAPI.confirmURL, accessKey: accessKey)
            let (code, data) = try await postJSON(url, body: body, headers: headers(mid: mid, ticket: ticket))
            if let reason = nonJsonReason(code, data) {
                return ConfirmResult(success: false, message: reason)
            }
            guard let json = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
                return ConfirmResult(success: false, message: "JSON 解析失败")
            }
            let ok = (json["success"] as? Bool) ?? false
            let d = (json["data"] as? [String: Any]) ?? [:]
            var signInfo = ""
            if let s = d["signInfo"] as? String { signInfo = s }
            else if let o = d["signInfo"] as? [String: Any],
                    let data = try? JSONSerialization.data(withJSONObject: o) {
                signInfo = String(data: data, encoding: .utf8) ?? ""
            }
            var front: [String] = []
            if let list = d["itemsList"] as? [[String: Any]] {
                for it in list { front.append((it["frontAmount"] as? String) ?? "") }
            }
            var quoted = ""
            if let o = try? JSONSerialization.jsonObject(with: Data(signInfo.utf8)) as? [String: Any] {
                quoted = String(describing: o["payTotalAmountAll"] ?? "")
            }
            return ConfirmResult(success: ok, signInfo: signInfo,
                                 couponCodeId: (d["couponCodeId"] as? String) ?? "",
                                 message: (json["message"] as? String) ?? "",
                                 notifyPhone: (d["notifyPhone"] as? String) ?? "",
                                 frontAmounts: front,
                                 payTotalAmountAll: quoted)
        } catch {
            return ConfirmResult(success: false, message: "网络异常：\(error.localizedDescription)")
        }
    }

    // ---------------------------------------------------------------- 下单（多件合单）
    func create(items: [PresaleItem], signInfo: String, couponCodeId: String,
                accessKey: String, mid: String, ticket: String,
                distId: Int, notifyPhone: String = "") async -> OrderResult {
        let body: [String: Any] = [
            "buyerId": 0, "cartOrderType": "", "dcepBankCode": "",
            "deviceInfo": profile.model, "deviceType": "3",
            "distId": distId, "from": "", "notifyPhone": notifyPhone,
            "orders": [[
                "shopId": 0, "merchantId": "0",
                "items": items.map { it -> [String: Any] in
                    ["itemsId": String(it.itemsId), "shopId": it.shopId, "cartId": "0",
                     "skuId": String(it.skuId), "amount": it.price, "skuNum": it.skuNum,
                     "frontAmount": it.frontAmount, "preDepositAmount": "",
                     "activityInfos": [] as [Any], "resourceType": 0,
                     "resourceId": 0, "merchantId": "0"]
                },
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
            if let reason = nonJsonReason(code, data) {
                return OrderResult(success: false, message: reason)
            }
            guard let json = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
                return OrderResult(success: false, message: "JSON 解析失败")
            }
            let d = (json["data"] as? [String: Any]) ?? [:]
            var ids: [String] = []
            if let list = d["orderList"] as? [Any] { ids = list.map { String(describing: $0) } }
            var payInfo = ""
            if let s = d["payInfo"] as? String { payInfo = s }
            else if let o = d["payInfo"] as? [String: Any],
                    let dat = try? JSONSerialization.data(withJSONObject: o) {
                payInfo = String(data: dat, encoding: .utf8) ?? ""
            }
            return OrderResult(success: (json["success"] as? Bool) ?? false,
                               orderId: ids.first ?? "", orderIds: ids,
                               message: (json["message"] as? String) ?? "",
                               payInfo: payInfo,
                               payChannelParam: (d["payChannelParam"] as? String) ?? "")
        } catch {
            return OrderResult(success: false, message: "网络异常：\(error.localizedDescription)")
        }
    }

    // ---------------------------------------------------------------- 商品详情
    func itemInfo(itemsId: Int64) async -> (skuId: Int64, price: String, title: String)? {
        let urlStr = "\(OrderAPI.detailURL)?itemsId=\(itemsId)&v=\(Int(Date().timeIntervalSince1970 * 1000))"
        guard let url = URL(string: urlStr) else { return nil }
        var req = URLRequest(url: url)
        req.setValue(uaWeb, forHTTPHeaderField: "User-Agent")
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        req.setValue("https://mall.bilibili.com/neul-next/detailuniversal/detail.html?page=detailuniversal_detail&itemsId=\(itemsId)",
                     forHTTPHeaderField: "Referer")
        do {
            let (data, _) = try await session.data(for: req)
            guard let json = try JSONSerialization.jsonObject(with: data) as? [String: Any],
                  (json["code"] as? Int) == 0,
                  let d = json["data"] as? [String: Any] else { return nil }
            let title = (d["name"] as? String) ?? ""
            let skuVO = d["itemsSkuListVO"] as? [String: Any]
            let skuList = skuVO?["itemsSkuList"] as? [[String: Any]]
            let first = skuList?.first ?? [:]
            let skuId = (first["id"] as? NSNumber)?.int64Value ?? 0
            let price = (first["price"] as? String) ?? (d["price"] as? String) ?? ""
            return (skuId, price, title)
        } catch {
            return nil
        }
    }

    // ---------------------------------------------------------------- 分享链接 / itemsId 解析
    func extractItemsId(_ raw: String) -> Int64? {
        var text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        text = text.replacingOccurrences(of: "&amp;", with: "&")
            .replacingOccurrences(of: "%3D", with: "=")
            .replacingOccurrences(of: "%3d", with: "=")
        if let r = text.range(of: "(?i)\\bitems?_?id=(\\d+)", options: .regularExpression) {
            let sub = String(text[r])
            if let eq = sub.range(of: "=") {
                let numStr = String(sub[eq.upperBound...])
                if let v = Int64(numStr) { return v }
            }
        }
        if text.count <= 19 && text.allSatisfy({ $0.isNumber }) { return Int64(text) }
        return nil
    }

    func resolveItemsId(_ raw: String) async -> Int64? {
        if let v = extractItemsId(raw) { return v }
        guard let re = try? NSRegularExpression(pattern: "https?://[^\\s\"'<>，。；、（）()【】]+"),
              let m = re.firstMatch(in: raw, range: NSRange(raw.startIndex..., in: raw)),
              let range = Range(m.range, in: raw) else { return nil }
        let link = String(raw[range])
        guard let url = URL(string: link) else { return nil }
        var req = URLRequest(url: url)
        req.setValue(uaWeb, forHTTPHeaderField: "User-Agent")
        do {
            let (data, _) = try await session.data(for: req)
            let body = String(data: data, encoding: .utf8) ?? ""
            if let v = extractItemsId(body) { return v }
            // 尝试在最终 URL 里找
            if let finalURL = url.absoluteString as String?,
               let v = extractItemsId(finalURL) { return v }
            return nil
        } catch { return nil }
    }

    // ---------------------------------------------------------------- 收藏夹
    func favorites(accessKey: String, mid: String, ticket: String,
                   page: Int, pageSize: Int = 20) async -> (items: [FavItem], hasNext: Bool) {
        let body: [String: Any] = ["network": "WiFi", "pageNum": page, "pageSize": pageSize]
        do {
            let url = Signer.url(OrderAPI.favURL, accessKey: accessKey)
            let (code, data) = try await postJSON(url, body: body, headers: headers(mid: mid, ticket: ticket))
            guard code == 200,
                  let json = try JSONSerialization.jsonObject(with: data) as? [String: Any],
                  (json["success"] as? Bool) == true,
                  let d = json["data"] as? [String: Any],
                  let vo = d["vo"] as? [String: Any],
                  let list = vo["list"] as? [[String: Any]] else { return ([], false) }
            var out: [FavItem] = []
            for o in list {
                let itemsId = (o["itemsId"] as? NSNumber)?.int64Value ?? 0
                let title = (o["title"] as? String) ?? ""
                var price = ""
                if let pd = o["priceDesc"] as? [String], let f = pd.first { price = f }
                let storeText = (o["storeShowText"] as? String) ?? ""
                let status = (o["storeItemStatus"] as? Int) ?? -1
                out.append(FavItem(itemsId: itemsId, title: title, price: price,
                                   storeShowText: storeText, storeItemStatus: status))
            }
            return (out, (vo["hasNextPage"] as? Bool) ?? false)
        } catch {
            return ([], false)
        }
    }
}
