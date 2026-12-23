//
//  Engines.swift  —  三个功能页的引擎（下单 / 预售 / 监控）
//

import Foundation
import Combine

// ============================================================ 下单页
@MainActor
final class OrderEngine: ObservableObject {
    @Published var items: [SavedItem] = Store.shared.savedItems
    @Published var running = false
    @Published var status: [Int64: String] = [:]
    @Published var logLines: [String] = []
    @Published var busyItem: Int64? = nil

    private var tasks: [Task<Void, Never>] = []
    private let api = OrderAPI()

    func save() { Store.shared.savedItems = items }

    func appendLog(_ s: String) {
        logLines.append("\(Self.hhmmss()) \(s)")
        if logLines.count > 300 { logLines.removeFirst(logLines.count - 300) }
    }

    static func hhmmss() -> String {
        let f = DateFormatter(); f.dateFormat = "HH:mm:ss"; return f.string(from: Date())
    }

    func addItem(itemsIdText: String) {
        guard let id = Int64(itemsIdText.trimmingCharacters(in: .whitespaces)) else {
            appendLog("itemsId 无效"); return
        }
        busyItem = id
        Task {
            if let info = await api.itemInfo(itemsId: id) {
                let item = SavedItem(itemsId: id, skuId: info.skuId, amount: info.price,
                                     payTotal: info.price, name: info.title, isChecked: true)
                if let idx = items.firstIndex(where: { $0.itemsId == id }) { items[idx] = item }
                else { items.insert(item, at: 0) }
                save()
                appendLog("已添加 \(info.title) sku=\(info.skuId) 价=\(info.price)")
            } else {
                appendLog("获取商品信息失败 itemsId=\(id)")
            }
            busyItem = nil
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
        guard !checked.isEmpty else { appendLog("没有勾选商品"); return }
        guard !Store.shared.orderAccessKey.isEmpty, !Store.shared.orderTicket.isEmpty else {
            appendLog("请先导入凭证"); return
        }
        CreateGate.shared.resetCounters()
        if !Store.shared.orderSessionId.isEmpty { api.sessionId = Store.shared.orderSessionId }
        running = true
        appendLog("开始撞单：\(checked.count) 个商品")
        for it in checked {
            tasks.append(Task { [weak self] in await self?.pump(it) })
        }
    }

    func stop() {
        running = false
        tasks.forEach { $0.cancel() }
        tasks.removeAll()
        appendLog("已停止")
    }

    private func pump(_ item: SavedItem) async {
        let st = Store.shared
        let api2 = api
        var attempt = 0
        while running && !Task.isCancelled {
            if CreateGate.shared.isBraked() {
                let remain = Int(CreateGate.shared.brakeRemainMs() / 1000)
                status[item.itemsId] = "⛔ 刹车中 剩 \(remain)s"
                try? await Task.sleep(nanoseconds: 1_000_000_000)
                continue
            }
            let ci = await api2.confirm(items: [PresaleItem(itemsId: item.itemsId, skuId: item.skuId, price: item.amount)],
                                        accessKey: st.orderAccessKey, mid: st.orderMid, ticket: st.orderTicket)
            if !ci.success {
                status[item.itemsId] = "确认失败：\(ci.message)"
                try? await Task.sleep(nanoseconds: UInt64(st.orderIntervalMs) * 1_000_000)
                continue
            }
            guard OrderEngine.quoteOK(ci.signInfo) else {
                status[item.itemsId] = "报价 0（未开售），只重试确认"
                try? await Task.sleep(nanoseconds: UInt64(st.orderIntervalMs) * 1_000_000)
                continue
            }
            switch CreateGate.shared.tryAcquire() {
            case .send:
                let r = await api2.create(items: [PresaleItem(itemsId: item.itemsId, skuId: item.skuId, price: item.amount)],
                                          signInfo: ci.signInfo, couponCodeId: ci.couponCodeId,
                                          accessKey: st.orderAccessKey, mid: st.orderMid, ticket: st.orderTicket,
                                          distId: Int(st.orderDistId) ?? 0, notifyPhone: ci.notifyPhone)
                CreateGate.shared.finish(message: r.message)
                if !r.orderIds.isEmpty {
                    status[item.itemsId] = "✅ 成单 \(r.orderIdsText)"
                    appendLog("成单 \(item.itemsId): \(r.orderIdsText)")
                    if st.autoPay { await autoPay(r) }
                    return
                }
                if r.message.contains("拥挤") { status[item.itemsId] = "前方拥挤，稍后重试" }
                else { status[item.itemsId] = "未成单：\(r.message.prefix(40))" }
                attempt = r.message.contains("拥挤") ? attempt + 1 : 0
            case .busy, .tooSoon:
                status[item.itemsId] = "闸门挡掉一发（单飞/间隔）"
            case .braked:
                status[item.itemsId] = "⛔ 刹车中"
            }
            try? await Task.sleep(nanoseconds: UInt64(st.orderIntervalMs) * 1_000_000)
        }
    }

    private func autoPay(_ r: OrderResult) async {
        let st = Store.shared
        if !r.payChannelParam.isEmpty {
            _ = PayLauncher.openAlipay(payChannelParam: r.payChannelParam)
            appendLog("已拉起支付宝")
            return
        }
        if !r.payInfo.isEmpty {
            let pay = PayAPI()
            let (param, msg) = await pay.pay(payInfo: r.payInfo, accessKey: st.orderAccessKey,
                                             mid: st.orderMid, ticket: st.orderTicket,
                                             sessionId: st.orderSessionId)
            if !param.isEmpty {
                _ = PayLauncher.openAlipay(payChannelParam: param)
                appendLog("已拉起支付宝（/pay/pay）")
            } else {
                appendLog("取支付串失败：\(msg)")
            }
        }
    }

    /// 报价 > 0 才放行
    static func quoteOK(_ signInfo: String) -> Bool {
        guard !signInfo.isEmpty else { return false }
        let keys = ["payTotalAmountAll", "payTotalAmount", "frontTotalAmount", "payTotalMoneyAll"]
        for k in keys {
            if let r = signInfo.range(of: "\"\(k)\"\\s*:\\s*\"?([0-9]+(?:\\.[0-9]+)?)", options: .regularExpression) {
                let sub = String(signInfo[r])
                if let colon = sub.range(of: ":") {
                    let v = sub[colon.upperBound...].trimmingCharacters(in: CharacterSet(charactersIn: "\" "))
                    if let d = Double(v), d > 0 { return true }
                }
            }
        }
        return false
    }
}

// ============================================================ 预售页
@MainActor
final class PresaleEngine: ObservableObject {
    @Published var items: [PresaleItem] = Store.shared.presaleItems
    @Published var running = false
    @Published var statusLine = "未开始"
    @Published var logLines: [String] = []
    @Published var successOrders: [String] = []

    private var task: Task<Void, Never>?
    // 预售页**独立**的设备身份（对齐 Android：预售页用自己那份抓包头，与下单页互不共用）
    private let api = OrderAPI(profile: DeviceProfile(seed: "PHK110|OnePlus|9090300|alifenfa|presale"))

    func save() { Store.shared.presaleItems = items }
    func log(_ s: String) {
        logLines.append("\(OrderEngine.hhmmss()) \(s)")
        if logLines.count > 200 { logLines.removeFirst(logLines.count - 200) }
    }

    func addItem(_ text: String) {
        let api2 = api
        Task {
            guard let id = await api2.resolveItemsId(text) else { log("解析失败：\(text)"); return }
            if items.contains(where: { $0.itemsId == id }) { log("已存在 \(id)"); return }
            guard let info = await api2.itemInfo(itemsId: id) else { log("取商品信息失败"); return }
            var it = PresaleItem(itemsId: id, skuId: info.skuId, price: info.price, name: info.title)
            // 定金展示兜底：总价 × 15%，真正的值由 confirm 回填
            if let p = Double(info.price) { it.frontAmount = String(format: "%.2f", p * 0.15) }
            items.append(it)
            save()
            log("已加入 \(info.title) 价 \(info.price) 定金 \(it.frontAmount)")
        }
    }

    func start() {
        guard !running else { return }
        let enabled = items.filter { $0.enabled }
        guard !enabled.isEmpty else { log("没有启用的商品"); return }
        CreateGate.shared.resetCounters()
        running = true
        log("开始抢购：\(enabled.count) 件合单")
        task = Task { [weak self] in await self?.loop(enabled) }
    }

    func stop() {
        running = false
        task?.cancel()
        log("已停止")
    }

    private func loop(_ enabled: [PresaleItem]) async {
        let st = Store.shared
        if !st.presaleSessionId.isEmpty { api.sessionId = st.presaleSessionId }
        while running && !Task.isCancelled {
            if CreateGate.shared.isBraked() {
                statusLine = "⛔ 刹车中 剩 \(Int(CreateGate.shared.brakeRemainMs() / 1000))s"
                try? await Task.sleep(nanoseconds: 1_000_000_000)
                continue
            }
            let c = await api.confirm(items: enabled, accessKey: st.presaleAccessKey,
                                      mid: st.presaleMid, ticket: st.presaleTicket)
            if !c.success {
                statusLine = "确认失败：\(c.message.prefix(40))"
                try? await Task.sleep(nanoseconds: UInt64(st.presaleIntervalMs) * 1_000_000)
                continue
            }
            // 把服务端逐件定金刷回商品池（顺序对齐、长度不等整批不信）
            if c.frontAmounts.count == enabled.count {
                for (i, f) in c.frontAmounts.enumerated() where !f.isEmpty && f != "null" {
                    if let idx = items.firstIndex(where: { $0.itemsId == enabled[i].itemsId }) {
                        items[idx].frontAmount = f
                    }
                }
            }
            guard OrderEngine.quoteOK(c.signInfo) else {
                statusLine = "报价 0（未开售），只重试确认"
                try? await Task.sleep(nanoseconds: UInt64(st.presaleIntervalMs) * 1_000_000)
                continue
            }
            switch CreateGate.shared.tryAcquire() {
            case .send:
                let r = await api.create(items: enabled, signInfo: c.signInfo, couponCodeId: c.couponCodeId,
                                         accessKey: st.presaleAccessKey, mid: st.presaleMid, ticket: st.presaleTicket,
                                         distId: Int(st.presaleDistId) ?? 0, notifyPhone: c.notifyPhone)
                CreateGate.shared.finish(message: r.message)
                if !r.orderIds.isEmpty {
                    successOrders = r.orderIds
                    statusLine = "✅ 成单 \(r.orderIds.count) 单：\(r.orderIdsText)"
                    log("成单 \(r.orderIdsText)")
                    running = false
                    if st.autoPay { await autoPay(r) }
                    return
                }
                statusLine = "未成单：\(r.message.prefix(40))"
            case .busy, .tooSoon:
                statusLine = "闸门挡掉一发"
            case .braked:
                statusLine = "⛔ 刹车中"
            }
            try? await Task.sleep(nanoseconds: UInt64(st.presaleIntervalMs) * 1_000_000)
        }
    }

    private func autoPay(_ r: OrderResult) async {
        let st = Store.shared
        if !r.payChannelParam.isEmpty {
            _ = PayLauncher.openAlipay(payChannelParam: r.payChannelParam)
            log("已拉起支付宝")
            return
        }
        guard !r.payInfo.isEmpty else { return }
        let pay = PayAPI()
        let (param, msg) = await pay.pay(payInfo: r.payInfo, accessKey: st.presaleAccessKey,
                                         mid: st.presaleMid, ticket: st.presaleTicket,
                                         sessionId: st.presaleSessionId)
        if !param.isEmpty { _ = PayLauncher.openAlipay(payChannelParam: param); log("已拉起支付宝") }
        else { log("取支付串失败：\(msg)") }
    }
}

// ============================================================ 监控页
@MainActor
final class MonitorEngine: ObservableObject {
    @Published var favs: [FavItem] = []
    @Published var running = false
    @Published var logLines: [String] = []
    @Published var intervalMs: Int = Store.shared.monitorIntervalMs
    @Published var autoOrder: Bool = Store.shared.autoOrder

    private var task: Task<Void, Never>?
    // 监控页**独立**的设备身份（对齐 Android：监控用自己那份抓包头）
    private let api = OrderAPI(profile: DeviceProfile(seed: "PHK110|OnePlus|9090300|alifenfa|fav"))

    func log(_ s: String) {
        logLines.append("\(OrderEngine.hhmmss()) \(s)")
        if logLines.count > 200 { logLines.removeFirst(logLines.count - 200) }
    }

    func start() {
        guard !running else { return }
        guard !Store.shared.favAccessKey.isEmpty else { log("请先导入监控凭证"); return }
        if !Store.shared.favSessionId.isEmpty { api.sessionId = Store.shared.favSessionId }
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
                let (list, next) = await api.favorites(accessKey: st.favAccessKey, mid: st.favMid,
                                                       ticket: st.favTicket, page: page)
                all.append(contentsOf: list)
                hasNext = next
                page += 1
            }
            let available = all.filter { $0.storeItemStatus == 0 && !$0.price.isEmpty }
            favs = all
            log("扫描完成：收藏夹 \(all.count) 件，有货 \(available.count) 件")
            if autoOrder, let target = available.first(where: { !orderedSet().contains($0.itemsId) }) {
                log("有货自动下单：\(target.itemsId)")
                Task { await self.orderOne(target) }
            }
            try? await Task.sleep(nanoseconds: UInt64(intervalMs) * 1_000_000)
        }
    }

    private func orderedSet() -> Set<Int64> {
        Set(Store.shared.orderedIds.split(separator: ",").compactMap { Int64($0) })
    }

    private func orderOne(_ item: FavItem) async {
        let st = Store.shared
        guard let info = await api.itemInfo(itemsId: item.itemsId) else { return }
        let pi = PresaleItem(itemsId: item.itemsId, skuId: info.skuId, price: info.price)
        let c = await api.confirm(items: [pi], accessKey: st.orderAccessKey,
                                  mid: st.orderMid, ticket: st.orderTicket)
        guard c.success, OrderEngine.quoteOK(c.signInfo) else { return }
        guard CreateGate.shared.tryAcquire() == .send else { return }
        let r = await api.create(items: [pi], signInfo: c.signInfo, couponCodeId: c.couponCodeId,
                                 accessKey: st.orderAccessKey, mid: st.orderMid, ticket: st.orderTicket,
                                 distId: Int(st.orderDistId) ?? 0, notifyPhone: c.notifyPhone)
        CreateGate.shared.finish(message: r.message)
        if !r.orderIds.isEmpty {
            var ids = Store.shared.orderedIds.split(separator: ",").map(String.init)
            ids.append(String(item.itemsId))
            Store.shared.orderedIds = ids.joined(separator: ",")
            log("监控自动下单成功 \(item.itemsId) -> \(r.orderIdsText)")
        }
    }
}
