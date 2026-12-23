//
//  Signer.swift
//  与 Android 版 bili_local/sign.py 完全一致（已用真实抓包向量验证）：
//     raw  = "&".join(sorted(key -> "k=v"))   // 值用字面值，不编码
//     sign = md5(raw + appsec)
//

import Foundation
import CryptoKit

enum Signer {

    // ---- 密钥（实测：抓包 ts=1791464239 的 15 个参数 -> b5de53cc221205c19c5c5b91ee8ea382）----
    static let appKey = "1d8b6e7d45233436"
    static let appSec = "560c52ccd288fed045859ed18bffd973"
    static let appSecMall = "e08be2d68aaaaf27"

    static let statistics = "%7B%22appId%22%3A1%2C%22platform%22%3A3%2C%22version%22%3A%229.9.0%22%2C%22abtest%22%3A%22%22%7D"

    static let mallFixed: [String: String] = [
        "appkey": appKey,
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
        "statistics": statistics,
        "tribeVersion": "0"
    ]

    static func md5(_ s: String) -> String {
        let digest = Insecure.MD5.hash(data: Data(s.utf8))
        return digest.map { String(format: "%02x", $0) }.joined()
    }

    /// 返回 (排序拼接串, sign)
    static func signQuery(_ params: [String: String], appSec: String = Signer.appSec) -> (String, String) {
        let raw = params.keys.sorted().map { "\($0)=\(params[$0] ?? "")" }.joined(separator: "&")
        return (raw, md5(raw + appSec))
    }

    /// 造完整 query 字符串（含 access_key / ts / sign），参数顺序为固定表顺序，末尾补 access_key、ts、sign
    static func signedQuery(accessKey: String,
                            ts: Int = Int(Date().timeIntervalSince1970),
                            extra: [String: String] = [:],
                            fixed: [String: String] = Signer.mallFixed) -> String {
        var p = fixed
        p["access_key"] = accessKey
        p["ts"] = String(ts)
        for (k, v) in extra { p[k] = v }
        let (_, sign) = signQuery(p)
        p["sign"] = sign
        return p.map { "\($0.key)=\($0.value)" }.joined(separator: "&")
    }

    static func url(_ base: String, accessKey: String, ts: Int = Int(Date().timeIntervalSince1970),
                    extra: [String: String] = [:]) -> URL {
        URL(string: base + "?" + signedQuery(accessKey: accessKey, ts: ts, extra: extra))!
    }
}
