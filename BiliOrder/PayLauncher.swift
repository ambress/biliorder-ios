//
//  PayLauncher.swift
//  下单成功后拉起支付宝。
//
//  Android 主路径是官方 SDK：com.alipay.sdk.app.PayTask.payV2(orderString, true)
//  （PayHelper.kt:38），`alipays://platformapi/startapp?appId=20000067&url=…` 只是兜底，
//  而且 PayHelper.kt:829 的实测注释写明这条入口对 alipay.trade.app.pay 的串「只会落到支付宝首页」。
//  iOS 上必须走官方 SDK 的 payOrder:fromScheme:callback:，才会进收银台。
//
//  注意：iOS 没有「无障碍输入」这种能力 —— 跨 App 注入按键是被系统禁止的，
//  所以 Android 那边「自动输密码」在 iOS 上不存在，只能由用户手动点确认。
//

import Foundation
import UIKit
import AlipaySDK

enum PayLauncher {

    /// 支付宝 SDK 回跳本 App 的 URL Scheme，必须与 Info.plist 的 CFBundleURLTypes 一致
    static let callbackScheme = "biliorder"

    /// 官方 SDK 路径（对齐 Android 的 PayTask.payV2）
    static func openAlipaySDK(orderString: String, onResult: @escaping (String) -> Void) -> Bool {
        guard !orderString.isEmpty else { return false }
        AlipaySDK.defaultService().payOrder(orderString, fromScheme: callbackScheme) { result in
            let dic = result ?? [:]
            let status = (dic["resultStatus"] as? String) ?? "?"
            let memo = (dic["memo"] as? String) ?? ""
            onResult("支付宝 SDK 回调 resultStatus=\(status) memo=\(memo)")
        }
        return true
    }

    /// 支付宝回跳本 App 时把 URL 交回 SDK（在 App 的 onOpenURL 里调）
    static func handleOpenURL(_ url: URL, onResult: @escaping (String) -> Void) {
        AlipaySDK.defaultService().processOrder(withPaymentResult: url) { result in
            let dic = result ?? [:]
            let status = (dic["resultStatus"] as? String) ?? "?"
            let memo = (dic["memo"] as? String) ?? ""
            onResult("支付宝回跳 resultStatus=\(status) memo=\(memo)")
        }
    }

    /// 兜底：把支付串放进 alipays:// 的 url 参数直接投递（Android 同款兜底，实测只落首页）
    static func openAlipay(payChannelParam: String) -> Bool {
        guard !payChannelParam.isEmpty else { return false }
        let encoded = percentEncode(payChannelParam)
        let str = "alipays://platformapi/startapp?appId=20000067&url=\(encoded)"
        guard let url = URL(string: str) else { return false }
        if UIApplication.shared.canOpenURL(url) {
            UIApplication.shared.open(url, options: [:], completionHandler: nil)
            return true
        }
        return false
    }

    /// 对齐 Android PayHelper.percentEncode：URLEncoder 的安全集（字母数字 . - * _）
    /// 再把 + → %20、* → %2A、%7E → ~，最终安全集 = RFC3986 unreserved
    static func percentEncode(_ s: String) -> String {
        var allowed = CharacterSet()
        allowed.insert(charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~")
        return s.addingPercentEncoding(withAllowedCharacters: allowed) ?? ""
    }
}
