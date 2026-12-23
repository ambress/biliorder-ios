//
//  OrderAPI.swift  —  Android OrderHelper.kt 的移植（confirm / create / 详情 / 收藏夹 / 分享链接）
//

import Foundation

final class OrderAPI {

    static let SECRET = "e08be2d68aaaaf27"
    static let confirmURL = "https://mall.bilibili.com/mall-c/order/confirm/base"
    static let createURL  = "https://mall.bilibili.com/mall-c/cart/na/shopOrderCreate"
    static let detailURL  = "https://mall.bilibili.com/mall-search-items/items/merchant/info"
    static let favURL     = "https://mall.bilibili.com/mall-c-search/fav/items"

    static let FIXED_PARAMS: [String: String] = [
        "appkey": "1d8b6e7d45233436",
        "brand": "OnePlus",
        "build": "9090300",
        "c_locale": "zh-Hans_CN",
        "channel": "alifenfa",
        "disable_rcmd": "0",
        "mVersion": "370",
        "mallVersion": "9090300",
        "mobi_app": "android",
        "platform": "android",
        "s_locale": "zh-Hans_CN",
        "statistics": "%7B%22appId%22%3A1%2C%22platform%22%3A3%2C%22version%22%3A%229.9.0%22%2C%22abtest%22%3A%22%22%7D",
        "tribeVersion": "0"
    ]

    /// 兜底 Headers（与 Android OrderHelper.DEFAULT_HEADERS 逐字一致）
    static let DEFAULT_HEADERS: [String: String] = [
        "Host": "mall.bilibili.com",
        "accept": "*/*",
        "app-key": "android64",
        "bili-http-engine": "ignet",
        "buvid": "XX26F6D2EAC3F85236916F08229F256529210",
        "devicefingerprint": "7073feacb7d954f9ee5325618eb5a80c",
        "env": "prod",
        "fp_local": "309d30f3aadff1ea3dd9855c647b063320261003112333d813bc7d5454afbf5d",
        "fp_remote": "309d30f3aadff1ea3dd9855c647b06332025112419585792cda0b7adaf9572be",
        "guestid": "26886963288489",
        "local_buvid": "XU1902D15E0C1FB6D9B90712A880EBFE5F287",
        "magent": "BILI_PHONE_ANDROID_15_9.9.0_9090300",
        "user-agent": "Mozilla/5.0 BiliDroid/9.9.0 (bbcallen@gmail.com) mallVersion/9090300 mNative/1 magent/BILI_PHONE_ANDROID_15_9.9.0_9090300 9.9.0 os/android model/PHK110 mobi_app/android build/9090300 channel/alifenfa innerVer/9090310 osVer/15 network/2",
        "x-bili-aurora-eid": "U1YCQlQHDlgD",
        "x-bili-locale-bin": "Cg4KAnpoEgRIYW5zGgJDThIICgJ6aBoCQ04iDUFzaWEvU2hhbmdoYWkqBiswODowMA==",
        "x-bili-metadata-ip-region": "CN",
        "x-bili-metadata-legal-region": "CN",
        "x-bili-network-bin": "CAEaBTQ2MDAxKgUNRUN8Pw",
        "x-bili-redirect": "1"
    ]

    static let HEADERS_TO_REMOVE: [String] = [
        "Host", "content-length", "Content-Length",
        "accept-encoding", "Accept-Encoding",
        "Connection", "connection",
        "Keep-Alive", "keep-alive",
        "Proxy-Connection", "proxy-connection"
    ]

    let session: URLSession
    let uaWeb = "Mozilla/5.0 (Linux; U; Android 15; zh-cn; PHK110 Build/AP3A.240617.008) AppleWebKit/537.36 (KHTML, like Gecko) Version/4.0 Chrome/115.0.5790.168 Mobile Safari/537.36 HeyTapBrowser/40.9.0.9"
    let shareUA = "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/122.0.0.0 Safari/537.36"

    init() {
        let cfg = URLSessionConfiguration.default
        cfg.httpMaximumConnectionsPerHost = 50
        cfg.timeoutIntervalForRequest = 15
        cfg.timeoutIntervalForResource = 20
        self.session = URLSession(configuration: cfg)
    }

    // ---------------------------------------------------------------- 签名
    static func buildUrl(_ baseUrl: String, accessKey: String, ts: String) -> URL {
        var params = FIXED_PARAMS
        params["access_key"] = accessKey
        params["ts"] = ts
        let sortedStr = params.keys.sorted().map { "\($0)=\(params[$0] ?? "")" }.joined(separator: "&")
        let sign = Signer.md5(sortedStr + SECRET)
        return URL(string: baseUrl + "?" + sortedStr + "&sign=" + sign)!
    }

    // ---------------------------------------------------------------- Headers
    static func isValidHeaderName(_ name: String) -> Bool {
        if name.isEmpty || name.contains(":") { return false }
        return name.unicodeScalars.allSatisfy { $0.value >= 0x21 && $0.value <= 0x7e }
    }

    static func isValidHeaderValue(_ v: String) -> Bool {
        v.unicodeScalars.allSatisfy { $0.value == 0x09 || ($0.value >= 0x20 && $0.value <= 0x7e) }
    }

    /// 抓包里导入的 Headers（每页各一份：order_headers / presale_headers）
    static func capturedHeaders(usePresale: Bool) -> [String: String] {
        let raw = usePresale ? Store.shared.presaleHeadersJson : Store.shared.orderHeadersJson
        if raw.isEmpty { return [:] }
        guard let data = raw.data(using: .utf8),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return [:] }
        var m: [String: String] = [:]
        for (k, v) in obj {
            guard let s = v as? String else { continue }
            if isValidHeaderName(k) && isValidHeaderValue(s) { m[k] = s }
        }
        return m
    }

    static func buildHeaders(usePresale: Bool) -> [String: String] {
        var result = DEFAULT_HEADERS
        for (k, v) in capturedHeaders(usePresale: usePresale) { result[k] = v }
        for k in HEADERS_TO_REMOVE { result.removeValue(forKey: k) }
        return result
    }

    private func applySafeHeaders(_ req: inout URLRequest, _ headers: [String: String]) {
        for (k, v) in headers {
            if OrderAPI.isValidHeaderName(k) && OrderAPI.isValidHeaderValue(v) {
                req.setValue(v, forHTTPHeaderField: k)
            }
        }
    }

    static func mallHeaders(ticket: String, mid: String, sessionId: String,
                            withTraceId: Bool = false, usePresale: Bool = false) -> [String: String] {
        var h = buildHeaders(usePresale: usePresale)
        h["x-bili-ticket"] = ticket
        h["x-bili-mid"] = mid
        h["session_id"] = sessionId
        h["traceid_end"] = "XX26F6D2EAC3F85236916F08229F256529210-\(Int(Date().timeIntervalSince1970 * 1000))"
        h["x-mall-client-session-id"] = UUID().uuidString.lowercased()
        if withTraceId {
            h["x-bili-trace-id"] = OrderAPI.traceId16() + ":" + OrderAPI.traceId16() + ":0:0"
        }
        return h
    }

    static func traceId16() -> String {
        String(UUID().uuidString.replacingOccurrences(of: "-", with: "").lowercased().prefix(16))
    }

    // ---------------------------------------------------------------- 基础请求
    private func post(_ url: URL, body: [String: Any], headers: [String: String]) async throws -> (Int, Data) {
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        applySafeHeaders(&req, headers)
        req.httpBody = try JSONSerialization.data(withJSONObject: body, options: [])
        let (data, resp) = try await session.data(for: req)
        return ((resp as? HTTPURLResponse)?.statusCode ?? -1, data)
    }

    static func nonJsonReason(code: Int, body: String) -> String? {
        let t = body.trimmingCharacters(in: .whitespacesAndNewlines)
        if t.hasPrefix("{") { return nil }
        let hint: String
        switch code {
        case 412: hint = "被风控拦下(412)：放慢节拍，或重新抓包换 ticket 后再试"
        case 403: hint = "被拒绝(403)：凭证/ticket 可能已失效"
        case 429: hint = "被限流(429)：服务端请求过多"
        default: hint = "响应不是 JSON"
        }
        let snip = String(t.prefix(60)).replacingOccurrences(of: "\n", with: " ").replacingOccurrences(of: "\r", with: " ")
        return "http=\(code) \(hint)｜\(snip)"
    }

    // ---------------------------------------------------------------- 金额/报价 工具（纯函数）
    static let PAY_TOTAL_RE = try! NSRegularExpression(pattern: "\"payTotalAmountAll\"\\s*:\\s*\"?([0-9]+(?:\\.[0-9]+)?)\"?")

    static func quotedAmountOf(_ signInfo: String) -> String {
        if signInfo.isEmpty { return "" }
        let ns = signInfo as NSString
        guard let m = PAY_TOTAL_RE.firstMatch(in: signInfo, range: NSRange(location: 0, length: ns.length)) else { return "" }
        if m.numberOfRanges > 1 {
            return ns.substring(with: m.range(at: 1))
        }
        return ""
    }

    static func sumMoney(_ values: [String]) -> String {
        if values.isEmpty { return "" }
        var sum = Decimal(0)
        var hasDecimal = false
        for raw in values {
            var t = raw.trimmingCharacters(in: .whitespacesAndNewlines)
                .replacingOccurrences(of: "¥", with: "")
                .replacingOccurrences(of: ",", with: "")
            if t.isEmpty { return "" }
            if t.hasPrefix("+") { t.removeFirst() }
            guard let v = Decimal(string: t) else { return "" }
            if t.contains(".") { hasDecimal = true }
            sum += v
        }
        if hasDecimal {
            var out = sum
            var r = Decimal()
            NSDecimalRound(&out, &sum, 2, .plain)
            r = out
            return NSDecimalString(&r, nil)
        }
        var out = sum
        var r = Decimal()
        NSDecimalRound(&r, &out, 0, .plain)
        return NSDecimalString(&r, nil)
    }

    // ---------------------------------------------------------------- 解析工具
    static func findCouponCodeId(_ json: [String: Any]) -> String {
        if let v = json["couponCodeId"] as? String, !v.isEmpty, v != "null" { return v }
        for (_, value) in json {
            if let o = value as? [String: Any] {
                let found = findCouponCodeId(o)
                if !found.isEmpty { return found }
            } else if let arr = value as? [Any] {
                for item in arr {
                    if let o = item as? [String: Any] {
                        let found = findCouponCodeId(o)
                        if !found.isEmpty { return found }
                    }
                }
            }
        }
        return ""
    }

    static func quoteOf(_ data: [String: Any], _ signInfo: String) -> String {
        let fromSign = quotedAmountOf(signInfo)
        if !fromSign.isEmpty { return fromSign }
        if let top = data["payTotalAmountAll"] as? String, !top.isEmpty, top != "null" { return top }
        if let cart = data["cartTotalAmount"] as? String, cart != "null" { return cart }
        return ""
    }

    static func notifyPhoneOf(_ data: [String: Any]) -> String {
        guard let list = data["inputDisplayList"] as? [[String: Any]] else { return "" }
        for one in list {
            if let np = one["notifyPhone"] as? [String: Any],
               let v = np["notifyValue"] as? String, !v.isEmpty, v != "null" { return v }
        }
        return ""
    }

    static func frontAmountsOf(_ data: [String: Any]) -> [String] {
        var out: [String] = []
        guard let arr = (data["itemsList"] as? [[String: Any]]) ?? (data["validList"] as? [[String: Any]]) else { return out }
        for one in arr {
            let front = (one["frontAmount"] as? String) ?? ""
            out.append(!front.isEmpty && front != "null" ? front : ((one["frontPrice"] as? String) ?? "0"))
        }
        return out
    }

    // ---------------------------------------------------------------- 确认订单（单件，下单页）
    func confirmSingle(itemsId: Int64, skuId: Int64, price: String,
                       accessKey: String, ticket: String, mid: String,
                       sessionId: String, source: String, msource: String,
                       usePresale: Bool = false) async -> ConfirmResult {
        let ts = String(Int(Date().timeIntervalSince1970))
        let url = OrderAPI.buildUrl(OrderAPI.confirmURL, accessKey: accessKey, ts: ts)
        let body: [String: Any] = [
            "activityInfo": ["activityId": 0, "type": 0],
            "cartOrderType": "1",
            "cartTotalMoneyAll": price,
            "deviceInfo": "PHK110",
            "deviceType": "3",
            "from": "",
            "items": [[
                "activityPrice": "", "cartId": 0, "frontPrice": "0",
                "itemsId": itemsId, "preDepositPrice": "0", "price": price,
                "shopId": 0, "skuId": skuId, "skuNum": 1
            ]],
            "itemsInfo": [:] as [String: Any],
            "msource": msource,
            "newOrderInfo": 2,
            "payTotalMoneyAll": price,
            "sdkVersion": "1.5.6",
            "secKill": 0,
            "source": source,
            "trackParam": ["mSource": msource],
            "track_id": ""
        ]
        var headers = OrderAPI.mallHeaders(ticket: ticket, mid: mid, sessionId: sessionId,
                                            withTraceId: true, usePresale: usePresale)
        headers["x-bili-trace-id"] = OrderAPI.traceId16() + ":" + OrderAPI.traceId16() + ":0:0"
        do {
            let (code, data) = try await post(url, body: body, headers: headers)
            let text = String(data: data, encoding: .utf8) ?? ""
            if let r = OrderAPI.nonJsonReason(code: code, body: text) {
                return ConfirmResult(success: false, message: r)
            }
            guard let json = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
                return ConfirmResult(success: false, message: "响应不是 JSON")
            }
            if (json["success"] as? Bool) != true {
                return ConfirmResult(success: false, message: (json["message"] as? String) ?? "确认订单失败")
            }
            let d = (json["data"] as? [String: Any]) ?? [:]
            guard let signInfo = d["signInfo"] as? String, !signInfo.isEmpty else {
                return ConfirmResult(success: false, message: "响应里没有 signInfo")
            }
            return ConfirmResult(success: true, signInfo: signInfo,
                                 couponCodeId: OrderAPI.findCouponCodeId(d), message: "成功",
                                 notifyPhone: OrderAPI.notifyPhoneOf(d),
                                 frontAmounts: OrderAPI.frontAmountsOf(d),
                                 payTotalAmountAll: OrderAPI.quoteOf(d, signInfo))
        } catch {
            return ConfirmResult(success: false, message: error.localizedDescription)
        }
    }

    // ---------------------------------------------------------------- 确认订单（多件，预售页）
    func confirmMulti(items: [PresaleItem], accessKey: String, ticket: String, mid: String,
                      sessionId: String, source: String, msource: String,
                      usePresale: Bool = true) async -> ConfirmResult {
        if items.isEmpty { return ConfirmResult(success: false, message: "商品池里没有启用的商品") }
        if accessKey.isEmpty || ticket.isEmpty { return ConfirmResult(success: false, message: "缺少凭证：请先导入抓包") }
        let ts = String(Int(Date().timeIntervalSince1970))
        let url = OrderAPI.buildUrl(OrderAPI.confirmURL, accessKey: accessKey, ts: ts)
        let total = OrderAPI.sumMoney(items.map { $0.price })
        let body: [String: Any] = [
            "activityInfo": ["activityId": 0, "type": 0],
            "cartOrderType": "1",
            "cartTotalMoneyAll": total,
            "deviceInfo": "PHK110",
            "deviceType": "3",
            "from": "",
            "items": items.map { it -> [String: Any] in
                ["activityPrice": "", "cartId": 0, "frontPrice": "0",
                 "itemsId": it.itemsId, "preDepositPrice": "0", "price": it.price,
                 "shopId": 0, "skuId": it.skuId, "skuNum": it.skuNum]
            },
            "itemsInfo": [:] as [String: Any],
            "msource": msource,
            "newOrderInfo": 2,
            "payTotalMoneyAll": total,
            "sdkVersion": "1.5.6",
            "secKill": 0,
            "source": source,
            "trackParam": ["mSource": msource],
            "track_id": ""
        ]
        let headers = OrderAPI.mallHeaders(ticket: ticket, mid: mid, sessionId: sessionId,
                                            withTraceId: true, usePresale: usePresale)
        do {
            let (code, data) = try await post(url, body: body, headers: headers)
            let text = String(data: data, encoding: .utf8) ?? ""
            if let r = OrderAPI.nonJsonReason(code: code, body: text) {
                return ConfirmResult(success: false, message: r)
            }
            guard let json = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
                return ConfirmResult(success: false, message: "响应不是 JSON")
            }
            if (json["success"] as? Bool) != true {
                return ConfirmResult(success: false, message: (json["message"] as? String) ?? "确认订单失败")
            }
            let d = (json["data"] as? [String: Any]) ?? [:]
            guard let signInfo = d["signInfo"] as? String, !signInfo.isEmpty else {
                return ConfirmResult(success: false, message: "响应里没有 signInfo")
            }
            return ConfirmResult(success: true, signInfo: signInfo,
                                 couponCodeId: OrderAPI.findCouponCodeId(d), message: "成功",
                                 notifyPhone: OrderAPI.notifyPhoneOf(d),
                                 frontAmounts: OrderAPI.frontAmountsOf(d),
                                 payTotalAmountAll: OrderAPI.quoteOf(d, signInfo))
        } catch {
            return ConfirmResult(success: false, message: error.localizedDescription)
        }
    }

    // ---------------------------------------------------------------- 下单（单件）
    func createSingle(itemsId: Int64, skuId: Int64, amount: String, signInfo: String,
                      couponCodeId: String, accessKey: String, ticket: String, mid: String,
                      sessionId: String, distId: Int64, source: String,
                      usePresale: Bool = false, notifyPhone: String = "") async -> OrderResult {
        let ts = String(Int(Date().timeIntervalSince1970))
        let url = OrderAPI.buildUrl(OrderAPI.createURL, accessKey: accessKey, ts: ts)
        let body: [String: Any] = [
            "buyerId": 0, "cartOrderType": "", "dcepBankCode": "",
            "deviceInfo": "PHK110", "deviceType": "3", "distId": distId,
            "from": "", "notifyPhone": notifyPhone,
            "orders": [[
                "shopId": 0, "merchantId": "0",
                "items": [[
                    "itemsId": String(itemsId), "shopId": "2233", "cartId": "0",
                    "skuId": String(skuId), "amount": amount, "skuNum": 1,
                    "frontAmount": "0", "preDepositAmount": "",
                    "activityInfos": [] as [Any], "resourceType": 0,
                    "resourceId": 0, "merchantId": "0"
                ]],
                "couponCodeId": couponCodeId
            ]],
            "payChannel": "alipay", "payChannelId": 10041, "realChannel": "open_alipay",
            "sdkVersion": "1.5.6", "secKill": 0, "shopIsNotice": 0,
            "signInfo": signInfo, "source": source,
            "subsidyIsSelected": -1, "supportQuickPay": "0", "term": -1, "track_id": ""
        ]
        let headers = OrderAPI.mallHeaders(ticket: ticket, mid: mid, sessionId: sessionId,
                                            withTraceId: false, usePresale: usePresale)
        do {
            let (code, data) = try await post(url, body: body, headers: headers)
            let text = String(data: data, encoding: .utf8) ?? ""
            if let r = OrderAPI.nonJsonReason(code: code, body: text) {
                return OrderResult(success: false, message: r)
            }
            guard let json = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
                return OrderResult(success: false, message: "响应不是 JSON")
            }
            return OrderAPI.parseCreateResult(json)
        } catch {
            return OrderResult(success: false, message: error.localizedDescription)
        }
    }

    // ---------------------------------------------------------------- 下单（多件合单）
    func createMulti(items: [PresaleItem], signInfo: String, couponCodeId: String,
                     accessKey: String, ticket: String, mid: String, sessionId: String,
                     distId: Int64, source: String, usePresale: Bool = true,
                     notifyPhone: String = "") async -> OrderResult {
        if items.isEmpty { return OrderResult(success: false, message: "商品池里没有启用的商品") }
        let ts = String(Int(Date().timeIntervalSince1970))
        let url = OrderAPI.buildUrl(OrderAPI.createURL, accessKey: accessKey, ts: ts)
        let body: [String: Any] = [
            "buyerId": 0, "cartOrderType": "", "dcepBankCode": "",
            "deviceInfo": "PHK110", "deviceType": "3", "distId": distId,
            "from": "", "notifyPhone": notifyPhone,
            "orders": [[
                "shopId": 0, "merchantId": "0",
                "items": items.map { it -> [String: Any] in
                    ["itemsId": String(it.itemsId), "shopId": it.shopId, "cartId": "0",
                     "skuId": String(it.skuId), "amount": it.price, "skuNum": it.skuNum,
                     "frontAmount": it.frontAmount, "preDepositAmount": "",
                     "activityInfos": [] as [Any], "resourceType": 0,
                     "resourceId": 0, "merchantId": "0"]
                },
                "couponCodeId": couponCodeId
            ]],
            "payChannel": "alipay", "payChannelId": 10041, "realChannel": "open_alipay",
            "sdkVersion": "1.5.6", "secKill": 0, "shopIsNotice": 0,
            "signInfo": signInfo, "source": source,
            "subsidyIsSelected": -1, "supportQuickPay": "0", "term": -1, "track_id": ""
        ]
        let headers = OrderAPI.mallHeaders(ticket: ticket, mid: mid, sessionId: sessionId,
                                            withTraceId: false, usePresale: usePresale)
        do {
            let (code, data) = try await post(url, body: body, headers: headers)
            let text = String(data: data, encoding: .utf8) ?? ""
            if let r = OrderAPI.nonJsonReason(code: code, body: text) {
                return OrderResult(success: false, message: r)
            }
            guard let json = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
                return OrderResult(success: false, message: "响应不是 JSON")
            }
            return OrderAPI.parseCreateResult(json)
        } catch {
            return OrderResult(success: false, message: error.localizedDescription)
        }
    }

    // ---------------------------------------------------------------- create 响应解析
    static func parseCreateResult(_ json: [String: Any]) -> OrderResult {
        let success = (json["success"] as? Bool) ?? false
        let data = (json["data"] as? [String: Any]) ?? [:]
        var orderIds: [String] = []
        if let list = data["orderList"] as? [Any] {
            for one in list {
                let s = String(describing: one)
                if !s.isEmpty && s != "null" { orderIds.append(s) }
            }
        }
        if orderIds.isEmpty, let single = data["orderId"] as? String, !single.isEmpty, single != "null" {
            orderIds.append(single)
        }
        var payInfo = ""
        if let o = data["payInfo"] as? [String: Any],
           let d = try? JSONSerialization.data(withJSONObject: o) {
            payInfo = String(data: d, encoding: .utf8) ?? ""
        }
        if payInfo.isEmpty, let s = data["payInfo"] as? String { payInfo = s }
        let payChannelParam = (data["payChannelParam"] as? String) ?? ""
        if orderIds.isEmpty {
            let raw = (json["message"] as? String) ?? ""
            let codeType = (data["codeType"] as? Int) ?? 0
            let codeMsg = (data["codeMsg"] as? String) ?? ""
            let detail = codeMsg.isEmpty ? "codeType=\(codeType)" : "codeType=\(codeType) codeMsg=\(codeMsg)"
            let kind = GrabGate.classify(success: success, orderCount: 0, message: detail)
            let msg = codeMsg.isEmpty ? (raw.isEmpty || raw == "null" ? GrabGate.humanMessage(kind, "") : raw) : codeMsg
            BLog.shared.logBrief("create-fail",
                                 brief: "没拿到订单号 kind=\(kind) msg=\(msg)（\(detail)）",
                                 full: "没拿到订单号 kind=\(kind) msg=\(msg)（\(detail)）")
            return OrderResult(success: false, orderId: "", orderIds: [], message: msg,
                               payInfo: payInfo, payChannelParam: payChannelParam)
        }
        return OrderResult(success: true, orderId: orderIds[0], orderIds: orderIds,
                           message: "成功", payInfo: payInfo, payChannelParam: payChannelParam)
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
        } catch { return nil }
    }

    // ---------------------------------------------------------------- itemsId / 分享链接
    static func extractItemsId(_ raw: String) -> Int64? {
        var text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        text = text.replacingOccurrences(of: "&amp;", with: "&")
            .replacingOccurrences(of: "%3D", with: "=")
            .replacingOccurrences(of: "%3d", with: "=")
        if let re = try? NSRegularExpression(pattern: "(?i)\\bitems?_?id=(\\d+)"),
           let m = re.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
           m.numberOfRanges > 1,
           let r = Range(m.range(at: 1), in: text),
           let v = Int64(text[r]) {
            return v
        }
        if text.count <= 19 && text.allSatisfy({ $0.isNumber }) { return Int64(text) }
        return nil
    }

    func resolveItemsId(_ rawInput: String) async -> Int64? {
        let raw = rawInput.trimmingCharacters(in: .whitespacesAndNewlines)
        if raw.isEmpty { return nil }
        if let v = OrderAPI.extractItemsId(raw) { return v }
        guard let urlRe = try? NSRegularExpression(pattern: "https?://[^\\s\"'<>，。；、（）()【】]+"),
              let m = urlRe.firstMatch(in: raw, range: NSRange(raw.startIndex..., in: raw)),
              let r = Range(m.range, in: raw) else { return nil }
        var current = String(raw[r])
        var hops = 0
        while hops < 5 {
            hops += 1
            guard let url = URL(string: current) else { break }
            var req = URLRequest(url: url)
            req.setValue(shareUA, forHTTPHeaderField: "User-Agent")
            req.setValue("text/html,application/xhtml+xml;q=0.9,*/*;q=0.8", forHTTPHeaderField: "Accept")
            let cfg = URLSessionConfiguration.default
            cfg.timeoutIntervalForRequest = 8
            let s = URLSession(configuration: cfg)
            do {
                let (data, resp) = try await s.data(for: req)
                let http = resp as? HTTPURLResponse
                let loc = http?.value(forHTTPHeaderField: "Location")
                if let loc = loc {
                    if let v = OrderAPI.extractItemsId(loc) { return v }
                    if loc.hasPrefix("http://") || loc.hasPrefix("https://") { current = loc; continue }
                    if let base = URL(string: current), let resolved = URL(string: loc, relativeTo: base) {
                        current = resolved.absoluteString; continue
                    }
                    break
                }
                let body = String(data: data, encoding: .utf8) ?? ""
                if let v = OrderAPI.extractItemsId(body) { return v }
                break
            } catch { return nil }
        }
        return nil
    }

    // ---------------------------------------------------------------- 收藏夹
    func favPage(pageNum: Int, pageSize: Int, accessKey: String, ticket: String,
                 mid: String, sessionId: String) async -> (items: [FavItem], hasNext: Bool) {
        let ts = String(Int(Date().timeIntervalSince1970))
        let url = OrderAPI.buildUrl(OrderAPI.favURL, accessKey: accessKey, ts: ts)
        let body: [String: Any] = ["network": "WiFi", "pageNum": pageNum, "pageSize": pageSize]
        let headers = OrderAPI.mallHeaders(ticket: ticket, mid: mid, sessionId: sessionId,
                                            withTraceId: false, usePresale: false)
        do {
            let (code, data) = try await post(url, body: body, headers: headers)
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
        } catch { return ([], false) }
    }

    /// 监控页兼容旧接口：confirm + create（单件）
    func orderCreateSingle(itemsId: Int64, skuId: Int64, amount: String,
                           accessKey: String, ticket: String, mid: String,
                           sessionId: String, distId: Int64) async -> OrderResult {
        let c = await confirmSingle(itemsId: itemsId, skuId: skuId, price: amount,
                                    accessKey: accessKey, ticket: ticket, mid: mid,
                                    sessionId: sessionId,
                                    source: Store.shared.orderSource, msource: Store.shared.orderMsource)
        if !c.success { return OrderResult(success: false, message: "确认订单失败：\(c.message)") }
        return await createSingle(itemsId: itemsId, skuId: skuId, amount: amount,
                                  signInfo: c.signInfo, couponCodeId: c.couponCodeId,
                                  accessKey: accessKey, ticket: ticket, mid: mid,
                                  sessionId: sessionId, distId: distId,
                                  source: Store.shared.orderSource,
                                  notifyPhone: c.notifyPhone)
    }
}
