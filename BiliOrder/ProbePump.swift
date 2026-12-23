//
//  ProbePump.swift  —  逐函数移植自 Android ProbePump.kt
//

import Foundation

enum ProbePump {
    static let MIN_LANES = 1
    static let MAX_LANES = 4
    static let DEFAULT_LANES = 4
    static let PERMIT_POLL_MS = 10
    static let RESULT_POLL_TIMEOUT_MS = 200
    static let STOP_SLICE_MS = 20
    static let QUEUE_PER_LANE = 8

    static func clampLanes(_ lanes: Int) -> Int { min(max(lanes, MIN_LANES), MAX_LANES) }

    /// 「最新的可发报价」下标：从后往前找第一个 >0 的；没有返回 -1
    static func newestQuotableIndex(_ quotes: [String]) -> Int {
        for i in stride(from: quotes.count - 1, through: 0, by: -1) {
            if GrabGate.shouldCreate(quotes[i]) { return i }
        }
        return -1
    }
}

enum GrabGate {

    enum FailureKind: String {
        case NONE, NO_ORDER, OUT_OF_STOCK, CROWDED, RISK_CONTROL, NOT_ON_SALE, UNKNOWN
    }

    static func amountOf(_ raw: String) -> Decimal? {
        var t = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        t = t.replacingOccurrences(of: "¥", with: "").replacingOccurrences(of: ",", with: "").replacingOccurrences(of: " ", with: "")
        if t.isEmpty { return nil }
        return Decimal(string: t)
    }

    static func shouldCreate(_ quotedAmount: String) -> Bool {
        guard let v = amountOf(quotedAmount) else { return false }
        return v > 0
    }

    static func classify(success: Bool, orderCount: Int, message: String) -> FailureKind {
        if orderCount > 0 { return .NONE }
        let m = message
        if m.contains("地址") || m.contains("手机号") || m.contains("券") || m.contains("参数") { return .UNKNOWN }
        if m.contains("库存不足") || m.contains("-205") { return .OUT_OF_STOCK }
        if m.contains("前方拥挤") || m.contains("稍后") || m.contains("重试") { return .CROWDED }
        if m.contains("风控") || m.contains("验证") || m.contains("412") || m.contains("拒绝") { return .RISK_CONTROL }
        if m.contains("开售") || m.contains("未开始") || m.contains("预售时间") { return .NOT_ON_SALE }
        if success { return .NO_ORDER }
        return .UNKNOWN
    }

    static func humanMessage(_ kind: FailureKind, _ raw: String) -> String {
        switch kind {
        case .NONE: return "已拿到订单号"
        case .NO_ORDER: return "响应没有订单号（多半是那一刻没货）"
        case .OUT_OF_STOCK: return "商品库存不足"
        case .CROWDED: return "前方拥挤，要降速冷却"
        case .RISK_CONTROL: return "被风控拦下：先停手，重新抓包换 ticket"
        case .NOT_ON_SALE: return "还没到开售时间"
        case .UNKNOWN: return raw.isEmpty ? "未知失败" : raw
        }
    }
}
