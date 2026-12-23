//
//  PayLauncher.swift
//  下单成功后拉起支付宝：把 payInfo / payChannelParam 塞进 alipays:// 的 url 参数。
//  和 Android 版 build_alipay_uri.py 的 A 案（整体 quote 一次）完全一致。
//
//  注意：iOS 没有「无障碍输入」这种能力 —— 跨 App 注入按键是被系统禁止的，
//  所以 Android 那边「自动输密码」在 iOS 上不存在，只能由用户手动点确认。
//

import Foundation
import UIKit

enum PayLauncher {

    /// 把支付宝支付串放进 alipays://，系统会跳到支付宝 App 的收银台
    static func openAlipay(payChannelParam: String) -> Bool {
        guard !payChannelParam.isEmpty else { return false }
        let encoded = payChannelParam.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? ""
        let str = "alipays://platformapi/startapp?appId=20000067&url=\(encoded)"
        guard let url = URL(string: str) else { return false }
        if UIApplication.shared.canOpenURL(url) {
            UIApplication.shared.open(url)
            return true
        }
        return false
    }
}
