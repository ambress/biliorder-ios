//
//  Engines.swift  —  三个功能页的引擎（对齐 Android：OrderFragment / PresaleGrabber / MonitorFragment）
//

import Foundation
import Combine

// ============================================================ 下单页（OrderFragment 的泵）
@MainActor
final class OrderEngine: ObservableObject {
    @Published var items: [SavedItem] = Store.shared.savedItems
    @Published var running = false
    @Published var itemStatus: [Int64: String] = [:]
    @Published var logLines: [String] = []
    @Published var intervalMs: Int = Store.shared.orderIntervalMs
    @Published var jitterMs: Int = Store.shared.orderJitterMs
    @Published var window: Int = Store.shared.orderWindow
    @Published var autoPay: Bool = Store.shared.autoPay

    private var isBatchOrdering = false
    private var tasks: [Task<Void, Never>] = []
    private let api = OrderAPI()
    private var statsByItem: [Int64: PumpStats] = [:]

    final class PumpStats {
        let window: Int
        var inFlight = 0
        var confirmSent = 0
        var createSent = 0
        var createDone = 0
        var gateSkip = 0
        var successCount = 0
        var placed = false
        var failReason = "刚刚开始，等待第一个响应…"
        var rttSum = 0
        var rttCount = 0
        var createRttSum = 0
        var createRttCount = 0

        init(window: Int) { self.window = window }
        func addRtt(_ ms: Int) { if ms > 0 { rttSum += ms; rttCount += 1 } }
        func avgRttMs() -> Int { rttCount > 0 ? rttSum / rttCount : 0 }
        func addCreateRtt(_ ms: Int) { if ms > 0 { createRttSum += ms; createRttCount += 1 } }
        func avgCreateRttMs() -> Int { createRttCount > 0 ? createRttSum / createRttCount : 0 }
        func cycleRttMs() -> Int {
            let c = avgRttMs(), k = avgCreateRttMs()
            if c > 0 && k > 0 { return Pacing.cycleRttMs(confirm: c, create: k) }
            return c > 0 ? c : 0
        }
    }

    func save() { Store.shared.savedItems = items }

    func appendLog(_ s: String) {
        logLines.append("\(Self.hhmmss()) \(s)")
        if logLines.count > 300 { logLines.removeFirst(logLines.count - 300) }
    }

    static func hhmmss() -> String {
        let f = DateFormatter(); f.dateFormat = "HH:mm:ss"; return f.string(from: Date())
    }

    // 添加商品（itemsId 或分享链接）
    func addItem(_ text: String) {
        Task {
            guard let id = await api.resolveItemsId(text) else {
                appendLog("解析失败：\(text)"); return
            }
            guard let info = await api.itemInfo(itemsId: id) else {
                appendLog("获取商品信息失败 itemsId=\(id)"); return
            }
            let item = SavedItem(itemsId: id, skuId: info.skuId, amount: info.price,
                                 payTotal: info.price, couponCode: "", name: info.title, isChecked: true)
            await MainActor.run {
                if let idx = items.firstIndex(where: { $0.itemsId == id }) { items[idx] = item }
                else { items.insert(item, at: 0) }
                save()
                appendLog("已添加：\(info.title) sku=\(info.skuId) 价=\(info.price)")
            }
        }
    }

    func remove(_ item: SavedItem) {
        items.removeAll { $0.itemsId == item.itemsId }
        save()
    }

    func toggle(_ item: SavedItem) {
        guard let i = items.firstIndex(where: { $0.itemsId == item.itemsId }) else { return }
        items[i].isChecked.toggle()
        save()
    }

    func start() {
        guard !running else { return }
        let checked = items.filter { $0.isChecked }
        guard !checked.isEmpty else { appendLog("请至少勾选一个商品"); return }
        guard Store.shared.hasOrderCredential else { appendLog("请先导入抓包数据"); return }
        CreateGate.shared.resetCounters()
        isBatchOrdering = true
        running = true
        appendLog("开始撞单：\(checked.count) 个商品 | 间隔 \(intervalMs)ms ± \(jitterMs)ms | 窗口 \(Pacing.clampWindow(window))")
        for item in checked {
            let st = PumpStats(window: Pacing.clampWindow(window))
            statsByItem[item.itemsId] = st
            tasks.append(Task { [weak self] in await self?.pump(item, st) })
        }
    }

    func stop() {
        isBatchOrdering = false
        running = false
        tasks.forEach { $0.cancel() }
        tasks.removeAll()
        appendLog("已停止")
    }

    private func pump(_ item: SavedItem, _ stats: PumpStats) async {
        let st = Store.shared
        var lastRateAt = Date()
        var lastRateSends = 0

        while isBatchOrdering && !stats.placed {
            if stats.inFlight >= stats.window {
                try? await Task.sleep(nanoseconds: 1_000_000)
                continue
            }
            stats.inFlight += 1
            stats.confirmSent += 1
            let sentAt = Date()

            let confirm = await api.confirmSingle(itemsId: item.itemsId, skuId: item.skuId, price: item.amount,
                                                  accessKey: st.orderAccessKey, ticket: st.orderTicket,
                                                  mid: st.orderMid, sessionId: st.orderSessionId,
                                                  source: st.orderSource, msource: st.orderMsource)
            stats.addRtt(Int(Date().timeIntervalSince(sentAt) * 1000))

            if confirm.success && !stats.placed {
                switch CreateGate.shared.tryAcquire() {
                case .send:
                    stats.createSent += 1
                    let createAt = Date()
                    let r = await api.createSingle(itemsId: item.itemsId, skuId: item.skuId,
                                                   amount: item.amount, signInfo: confirm.signInfo,
                                                   couponCodeId: confirm.couponCodeId,
                                                   accessKey: st.orderAccessKey, ticket: st.orderTicket,
                                                   mid: st.orderMid, sessionId: st.orderSessionId,
                                                   distId: Int64(st.orderDistId) ?? 0,
                                                   source: st.orderSource,
                                                   notifyPhone: confirm.notifyPhone)
                    stats.createDone += 1
                    stats.addCreateRtt(Int(Date().timeIntervalSince(createAt) * 1000))
                    CreateGate.shared.finish(message: r.message)
                    await handleCreateResult(item: item, stats: stats, result: r)
                default:
                    stats.gateSkip += 1
                }
            } else if !confirm.success {
                stats.failReason = "确认失败：\(confirm.message)"
            }
            stats.inFlight -= 1

            let now = Date()
            if Int(now.timeIntervalSince(lastRateAt)) >= 1 {
                let rate = Pacing.measuredPerSec(stats.confirmSent - lastRateSends,
                                                 elapsedMs: Int(now.timeIntervalSince(lastRateAt) * 1000))
                lastRateAt = now
                lastRateSends = stats.confirmSent
                itemStatus[item.itemsId] = statusLine(item, stats: stats, rate: rate)
            }

            // 间隔：interval ± jitter（刹车期间放宽到 1s）
            var wait = Pacing.waitMs(intervalMs: intervalMs, jitterMs: jitterMs)
            if CreateGate.shared.isBraked() { wait = max(wait, 1000) }
            if wait > 0 { try? await Task.sleep(nanoseconds: UInt64(wait) * 1_000_000) }
        }
    }

    private func handleCreateResult(item: SavedItem, stats: PumpStats, result: OrderResult) async {
        if result.success && !result.orderId.isEmpty {
            stats.successCount += 1
            stats.placed = true
            itemStatus[item.itemsId] = "✅ 成功！订单号：\(result.orderId)（confirm \(stats.confirmSent) / create \(stats.createSent)）"
            appendLog("撞到订单 \(result.orderId)")
            if stats.successCount == 1 && autoPay {
                await autoPayFor(item: item, result: result)
            } else if stats.successCount > 1 {
                appendLog("又撞到一单：\(result.orderId)（不重复拉起支付宝）")
            }
        } else {
            stats.failReason = result.message
            itemStatus[item.itemsId] = "未成单：\(result.message.prefix(60))"
        }
    }

    private func autoPayFor(item: SavedItem, result: OrderResult) async {
        let st = Store.shared
        if result.payChannelParam.isEmpty && result.payInfo.isEmpty {
            appendLog("下单响应未带 payInfo，无法自动支付"); return
        }
        var param = result.payChannelParam
        if param.isEmpty {
            let pay = PayAPI()
            let (p, _, msg) = await pay.preparePayChannelParam(payInfoJson: result.payInfo,
                                                            accessKey: st.orderAccessKey,
                                                            ticket: st.orderTicket, mid: st.orderMid,
                                                            sessionId: st.orderSessionId, usePresale: false)
            if p.isEmpty { appendLog("取支付串失败：\(msg)"); return }
            param = p
        }
        if PayLauncher.openAlipaySDK(orderString: param, onResult: { msg in BLog.shared.log("pay", msg) }) {
            appendLog("已交给支付宝 SDK 拉起收银台（payOrder fromScheme=\(PayLauncher.callbackScheme)）")
        } else if PayLauncher.openAlipay(payChannelParam: param) {
            appendLog("SDK 未拿到支付串，走 alipays:// 兜底投递")
        } else {
            appendLog("拉起支付宝失败：支付串为空")
        }
    }

    private func statusLine(_ item: SavedItem, stats: PumpStats, rate: Double) -> String {
        let gate = CreateGate.shared.statusText()
        return "[\(item.name)] 已撞 \(stats.confirmSent) | 下单 \(stats.createSent)（回 \(stats.createDone) / 在途 \(stats.inFlight)/\(stats.window) / 闸门挡 \(stats.gateSkip)）| 实发 \(String(format: "%.1f", rate)) 次/秒 | 成功 \(stats.successCount) | RTT \(stats.avgRttMs())ms | \(gate) | 最近：\(stats.failReason)"
    }
}

// ============================================================ 预售页（PresaleGrabber：探针 lanes + 判定 + 单发 create）
@MainActor
final class PresaleEngine: ObservableObject {
    @Published var items: [PresaleItem] = Store.shared.presaleItems
    @Published var running = false
    @Published var statusLine = "未开始"
    @Published var logLines: [String] = []
    @Published var orderIds: [String] = []
    @Published var payInfos: [String] = []
    @Published var attempts = 0
    @Published var inFlight = 0
    @Published var intervalMs: Int = Store.shared.presaleIntervalMs
    @Published var lanes: Int = ProbePump.clampLanes(Store.shared.presaleLanes)
    @Published var autoPay: Bool = Store.shared.presaleAutoPay

    private var task: Task<Void, Never>?
    private let api = OrderAPI()

    func save() { Store.shared.presaleItems = items }

    func log(_ s: String) {
        logLines.append("\(OrderEngine.hhmmss()) \(s)")
        if logLines.count > 200 { logLines.removeFirst(logLines.count - 200) }
    }

    func addItem(_ text: String) {
        Task {
            guard let id = await api.resolveItemsId(text) else { log("解析失败：\(text)"); return }
            if items.contains(where: { $0.itemsId == id }) { log("已存在 \(id)"); return }
            guard let info = await api.itemInfo(itemsId: id) else { log("取商品信息失败"); return }
            var it = PresaleItem(itemsId: id, skuId: info.skuId, price: info.price, name: info.title)
            if let p = Double(info.price) { it.frontAmount = String(format: "%.2f", p * 0.15) }
            await MainActor.run {
                items.append(it); save()
                log("已加入 \(info.title) 价 \(info.price) 定金 \(it.frontAmount)")
            }
        }
    }

    func start() {
        guard !running else { return }
        let enabled = items.filter { $0.enabled }
        guard !enabled.isEmpty else { log("先加入并勾选至少一件商品"); return }
        guard Store.shared.hasPresaleCredential else { log("请先导入预售凭证"); return }
        CreateGate.shared.resetCounters()
        running = true
        attempts = 0
        inFlight = 0
        orderIds = []
        payInfos = []
        log("开始抢购：\(enabled.count) 件一次下单，探测 \(lanes) 路，出发间隔 ≥\(intervalMs)ms")
        task = Task { [weak self] in await self?.loop(enabled) }
    }

    func stop() {
        running = false
        task?.cancel()
        log("已停止")
    }

    /// 一轮 N 路 confirm（Android ProbePump 的 4 路并行探测）：错开 15ms 依次发出，全部回来后统一挑选
    private func probeRound(_ enabled: [PresaleItem]) async -> [ConfirmResult] {
        let st = Store.shared
        let n = max(1, ProbePump.clampLanes(lanes))
        return await withTaskGroup(of: ConfirmResult.self) { group in
            for i in 0..<n {
                let delay = UInt64(i * 15) * 1_000_000
                group.addTask { [api] in
                    if delay > 0 { try? await Task.sleep(nanoseconds: delay) }
                    return await api.confirmMulti(items: enabled, accessKey: st.presaleAccessKey,
                                                  ticket: st.presaleTicket, mid: st.presaleMid,
                                                  sessionId: st.presaleSessionId,
                                                  source: st.presaleSource, msource: st.presaleMsource,
                                                  usePresale: true)
                }
            }
            var out: [ConfirmResult] = []
            for await r in group { out.append(r) }
            return out
        }
    }

    private func loop(_ enabled: [PresaleItem]) async {
        let st = Store.shared
        while running && !Task.isCancelled {
            if CreateGate.shared.isBraked() {
                statusLine = "⛔ 刹车中 剩 \(Int(CreateGate.shared.brakeRemainMs() / 1000))s"
                try? await Task.sleep(nanoseconds: 1_000_000_000)
                continue
            }
            let results = await probeRound(enabled)
            let ok = results.filter { $0.success }
            if ok.isEmpty {
                statusLine = "确认失败：\(String(results.first?.message.prefix(40) ?? "无响应"))"
                try? await Task.sleep(nanoseconds: UInt64(intervalMs) * 1_000_000)
                continue
            }
            // 「最新的可发报价」：从后往前找第一个 payTotalAmountAll > 0 的
            let idx = ProbePump.newestQuotableIndex(ok.map { $0.payTotalAmountAll })
            guard idx >= 0 else {
                let latest = ok.last!
                if latest.frontAmounts.count == enabled.count {
                    for (i, f) in latest.frontAmounts.enumerated() where !f.isEmpty && f != "null" {
                        if let k = items.firstIndex(where: { $0.itemsId == enabled[i].itemsId }) {
                            items[k].frontAmount = f
                        }
                    }
                }
                statusLine = "报价 0（未开售），只重试确认"
                try? await Task.sleep(nanoseconds: UInt64(intervalMs) * 1_000_000)
                continue
            }
            let c = ok[idx]
            if c.frontAmounts.count == enabled.count {
                for (i, f) in c.frontAmounts.enumerated() where !f.isEmpty && f != "null" {
                    if let k = items.firstIndex(where: { $0.itemsId == enabled[i].itemsId }) {
                        items[k].frontAmount = f
                    }
                }
            }
            switch CreateGate.shared.tryAcquire() {
            case .send:
                attempts += 1
                let r = await api.createMulti(items: enabled, signInfo: c.signInfo,
                                              couponCodeId: c.couponCodeId,
                                              accessKey: st.presaleAccessKey, ticket: st.presaleTicket,
                                              mid: st.presaleMid, sessionId: st.presaleSessionId,
                                              distId: Int64(st.presaleDistId) ?? 0,
                                              source: st.presaleSource, usePresale: true,
                                              notifyPhone: c.notifyPhone)
                CreateGate.shared.finish(message: r.message)
                if !r.orderIds.isEmpty {
                    orderIds = r.orderIds
                    payInfos = r.payInfo.isEmpty ? [] : [r.payInfo]
                    statusLine = "✅ 成单 \(r.orderIds.count) 单：\(r.orderIdsText)"
                    log("成单 \(r.orderIdsText)")
                    running = false
                    // 预售页「成单后自动跳转支付宝」开关，默认 true（= Android PresaleFragment.autoPayIfNeeded 的无条件行为）
                    if autoPay {
                        await launchAutoPay(r)
                    } else {
                        log("已成单，自动跳转支付宝开关关闭")
                    }
                    return
                }
                statusLine = "未成单：\(String(r.message.prefix(40)))"
            case .busy, .tooSoon:
                statusLine = "闸门挡掉一发"
            case .braked:
                statusLine = "⛔ 刹车中"
            }
            try? await Task.sleep(nanoseconds: UInt64(intervalMs) * 1_000_000)
        }
    }

    private func launchAutoPay(_ r: OrderResult) async {
        let st = Store.shared
        var param = r.payChannelParam
        if param.isEmpty && !r.payInfo.isEmpty {
            let pay = PayAPI()
            let (p, _, msg) = await pay.preparePayChannelParam(payInfoJson: r.payInfo,
                                                            accessKey: st.presaleAccessKey,
                                                            ticket: st.presaleTicket, mid: st.presaleMid,
                                                            sessionId: st.presaleSessionId, usePresale: true)
            if p.isEmpty { log("取支付串失败：\(msg)"); return }
            param = p
        }
        if !param.isEmpty {
            if PayLauncher.openAlipaySDK(orderString: param, onResult: { msg in BLog.shared.log("pay", msg) }) {
                log("已交给支付宝 SDK 拉起收银台（payOrder fromScheme=\(PayLauncher.callbackScheme)）")
            } else if PayLauncher.openAlipay(payChannelParam: param) {
                log("SDK 未拿到支付串，走 alipays:// 兜底投递")
            } else {
                log("拉起支付宝失败：支付串为空")
            }
        }
    }
}

// ============================================================ 监控页（MonitorFragment）
@MainActor
final class MonitorEngine: ObservableObject {
    @Published var favs: [FavItem] = []
    @Published var running = false
    @Published var logLines: [String] = []
    @Published var intervalMs: Int = Store.shared.monitorIntervalMs
    @Published var autoOrder: Bool = Store.shared.autoOrder

    private var task: Task<Void, Never>?
    private let api = OrderAPI()
    private var orderedSet: Set<Int64> = []
    private var uncheckedSet: Set<Int64> = []

    init() {
        orderedSet = Set(Store.shared.orderedIds.split(separator: ",").compactMap { Int64($0) })
        uncheckedSet = Set(Store.shared.uncheckedIds.split(separator: ",").compactMap { Int64($0) })
    }

    func log(_ s: String) {
        logLines.append("\(OrderEngine.hhmmss()) \(s)")
        if logLines.count > 200 { logLines.removeFirst(logLines.count - 200) }
    }

    func start() {
        guard !running else { return }
        guard Store.shared.hasFavCredential else { log("请先导入监控凭证"); return }
        running = true
        log("开始监控，间隔 \(intervalMs)ms")
        task = Task { [weak self] in await self?.loop() }
    }

    func stop() { running = false; task?.cancel(); log("监控已停止") }

    private func loop() async {
        let st = Store.shared
        while running && !Task.isCancelled {
            var all: [FavItem] = []
            var page = 1
            var hasNext = true
            while hasNext && page <= 20 {
                let (list, next) = await api.favPage(pageNum: page, pageSize: 20,
                                                     accessKey: st.favAccessKey, ticket: st.favTicket,
                                                     mid: st.favMid, sessionId: st.favSessionId)
                all.append(contentsOf: list)
                hasNext = next
                page += 1
            }
            let available = all.filter { $0.storeItemStatus == 0 && !$0.price.isEmpty }
            favs = all.map { f in
                var x = f
                x.isOrdered = orderedSet.contains(f.itemsId)
                return x
            }
            log("扫描完成：收藏夹 \(all.count) 件，有货 \(available.count) 件")
            if autoOrder {
                for item in available where !orderedSet.contains(item.itemsId) && !uncheckedSet.contains(item.itemsId) {
                    log("有货自动下单：\(item.itemsId)")
                    await orderOne(item)
                    break
                }
            }
            try? await Task.sleep(nanoseconds: UInt64(intervalMs) * 1_000_000)
        }
    }

    private func orderOne(_ item: FavItem) async {
        let st = Store.shared
        guard let info = await api.itemInfo(itemsId: item.itemsId) else { return }
        let r = await api.orderCreateSingle(itemsId: item.itemsId, skuId: info.skuId, amount: info.price,
                                            accessKey: st.orderAccessKey, ticket: st.orderTicket,
                                            mid: st.orderMid, sessionId: st.orderSessionId,
                                            distId: Int64(st.orderDistId) ?? 0)
        if r.success {
            orderedSet.insert(item.itemsId)
            Store.shared.orderedIds = orderedSet.map(String.init).joined(separator: ",")
            log("自动下单成功 \(item.itemsId) -> \(r.orderId)")
            favs = favs.map { f in
                var x = f; if f.itemsId == item.itemsId { x.isOrdered = true }; return x
            }
        } else {
            log("自动下单失败 \(item.itemsId)：\(r.message)")
        }
    }

    func setUnchecked(_ id: Int64, unchecked: Bool) {
        if unchecked { uncheckedSet.insert(id) } else { uncheckedSet.remove(id) }
        Store.shared.uncheckedIds = uncheckedSet.map(String.init).joined(separator: ",")
    }
}
