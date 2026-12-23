//
//  OrderEngine.swift
//  下单泵（单线程、create 单飞、经 CreateGate 闸门）。
//

import Foundation
import Combine

@MainActor
final class OrderEngine: ObservableObject {

    @Published var running = false
    @Published var statusLine = "未开始"
    @Published var logLines: [String] = []

    // 凭证（用户填）
    @Published var accessKey = ""
    @Published var ticket = ""
    @Published var mid = ""
    @Published var distId = "0"
    @Published var sessionId = ""
    @Published var itemsId = ""
    @Published var skuId = ""
    @Published var amount = ""

    @Published var intervalMs: Double = 50
    @Published var autoPay = true

    private var task: Task<Void, Never>?
    private let api = OrderAPI()

    private var confirmSent = 0
    private var createSent = 0
    private var successCount = 0

    func log(_ s: String) {
        let line = "[\(Self.time(Date()))] \(s)"
        logLines.append(line)
        if logLines.count > 200 { logLines.removeFirst(logLines.count - 200) }
    }

    static func time(_ d: Date) -> String {
        let f = DateFormatter(); f.dateFormat = "HH:mm:ss"; return f.string(from: d)
    }

    func start() {
        guard !running else { return }
        running = true
        confirmSent = 0; createSent = 0; successCount = 0
        CreateGate.shared.resetCounters()
        log("开始撞单 itemsId=\(itemsId) interval=\(Int(intervalMs))ms")
        task = Task { [weak self] in await self?.loop() }
    }

    func stop() {
        running = false
        task?.cancel()
        log("已停止")
        statusLine = "已停止"
    }

    private func loop() async {
        let itemId = Int64(itemsId) ?? 0
        let sku = Int64(skuId) ?? 0

        while running && !Task.isCancelled {
            if CreateGate.shared.isBraked() {
                let remain = Int(CreateGate.shared.brakeRemainMs() / 1000)
                statusLine = "⛔ 刹车中 剩 \(remain)s（create 一发不打）"
                try? await Task.sleep(nanoseconds: 1_000_000_000)
                continue
            }

            confirmSent += 1
            let c = await api.confirm(itemsId: itemId, skuId: sku, amount: amount,
                                      accessKey: accessKey, mid: mid, ticket: ticket)
            if !c.success {
                statusLine = "[\(itemId)] 确认失败：\(c.message)"
                try? await Task.sleep(nanoseconds: UInt64(intervalMs * 1_000_000))
                continue
            }

            // 只有拿到非 0 报价才发 create（0 报价 = 未开售/售罄，一发都不发）
            guard Self.quoteOK(c.signInfo) else {
                statusLine = "[\(itemId)] 报价 0，只重试确认｜\(CreateGate.shared.statusText())"
                try? await Task.sleep(nanoseconds: UInt64(intervalMs * 1_000_000))
                continue
            }

            switch CreateGate.shared.tryAcquire() {
            case .send:
                createSent += 1
                let r = await api.create(itemsId: itemId, skuId: sku, amount: amount,
                                         signInfo: c.signInfo, couponCodeId: c.couponCodeId,
                                         accessKey: accessKey, mid: mid, ticket: ticket,
                                         distId: Int(distId) ?? 0, notifyPhone: c.notifyPhone)
                CreateGate.shared.finish(message: r.message)

                if !r.orderIds.isEmpty {
                    successCount += 1
                    statusLine = "✅ 成单：\(r.orderIds.joined(separator: " / "))"
                    log("成单 \(r.orderIds)")
                    running = false
                    if autoPay {
                        if !r.payChannelParam.isEmpty {
                            _ = PayLauncher.openAlipay(payChannelParam: r.payChannelParam)
                            log("已拉起支付宝（响应直出 payChannelParam）")
                        } else if !r.payInfo.isEmpty {
                            log("无 payChannelParam，走 /pay/pay 取串…")
                            let pay = PayAPI()
                            let sid = sessionId.isEmpty ? DeviceIdentity.sessionId(DeviceProfile()) : sessionId
                            let (param, msg) = await pay.pay(payInfo: r.payInfo, accessKey: accessKey,
                                                             mid: mid, ticket: ticket, sessionId: sid)
                            if !param.isEmpty {
                                _ = PayLauncher.openAlipay(payChannelParam: param)
                                log("已拉起支付宝（/pay/pay 返回）")
                            } else {
                                log("取支付串失败：\(msg)")
                            }
                        }
                    }
                    break
                }
                statusLine = "[\(itemId)] 未成单：\(r.message)｜\(CreateGate.shared.statusText())"
            case .busy, .tooSoon:
                statusLine = "[\(itemId)] 闸门挡掉一发（单飞/间隔）｜\(CreateGate.shared.statusText())"
            case .braked:
                statusLine = "[\(itemId)] ⛔ 刹车中｜\(CreateGate.shared.statusText())"
            }

            try? await Task.sleep(nanoseconds: UInt64(intervalMs * 1_000_000))
        }
    }

    /// 报价 > 0 才放行（抓包实测：报价 0 时 create 必失败）
    static func quoteOK(_ signInfo: String) -> Bool {
        guard !signInfo.isEmpty else { return false }
        let keys = ["payTotalAmountAll", "payTotalAmount", "frontTotalAmount", "payTotalMoneyAll"]
        for k in keys {
            if let r = signInfo.range(of: "\"\(k)\"\\s*:\\s*\"?([0-9]+(?:\\.[0-9]+)?)", options: .regularExpression) {
                let sub = String(signInfo[r]).replacingOccurrences(of: "\"", with: "")
                let parts = sub.split(separator: ":")
                if parts.count == 2, let v = Double(parts[1].trimmingCharacters(in: .whitespaces)) {
                    return v > 0
                }
            }
        }
        return false
    }
}
