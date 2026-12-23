//
//  BiliOrderApp.swift
//

import SwiftUI

@main
struct BiliOrderApp: App {
    var body: some Scene {
        WindowGroup {
            ContentView()
                .onOpenURL { url in
                    // 支付宝付完跳回 biliorder://… —— 交给 SDK 解出 resultStatus
                    PayLauncher.handleOpenURL(url) { msg in
                        BLog.shared.log("pay", msg)
                    }
                }
        }
    }
}
