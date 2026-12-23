//
//  Store.swift  —  UserDefaults 持久化（对齐 Android PrefsHelper）
//

import Foundation

final class Store {
    static let shared = Store()
    private let d = UserDefaults.standard

    // ---------------- 下单页凭证 ----------------
    var orderAccessKey: String { get { d.string(forKey: "order_access_key") ?? "" } set { d.set(newValue, forKey: "order_access_key") } }
    var orderTicket: String    { get { d.string(forKey: "order_ticket") ?? "" } set { d.set(newValue, forKey: "order_ticket") } }
    var orderMid: String       { get { d.string(forKey: "order_mid") ?? "" } set { d.set(newValue, forKey: "order_mid") } }
    var orderSessionId: String { get { d.string(forKey: "order_session_id") ?? "" } set { d.set(newValue, forKey: "order_session_id") } }
    var orderDistId: String    { get { d.string(forKey: "order_dist_id") ?? "0" } set { d.set(newValue, forKey: "order_dist_id") } }
    var orderSource: String    { get { d.string(forKey: "order_source") ?? "bilibiliapp" } set { d.set(newValue, forKey: "order_source") } }
    var orderMsource: String   { get { d.string(forKey: "order_msource") ?? "bilibiliapp" } set { d.set(newValue, forKey: "order_msource") } }

    // ---------------- 预售页凭证（与下单页完全分开，对齐 Android presale_* 命名空间） ----------------
    var presaleAccessKey: String { get { d.string(forKey: "presale_access_key") ?? "" } set { d.set(newValue, forKey: "presale_access_key") } }
    var presaleTicket: String    { get { d.string(forKey: "presale_ticket") ?? "" } set { d.set(newValue, forKey: "presale_ticket") } }
    var presaleMid: String       { get { d.string(forKey: "presale_mid") ?? "" } set { d.set(newValue, forKey: "presale_mid") } }
    var presaleSessionId: String { get { d.string(forKey: "presale_session_id") ?? "" } set { d.set(newValue, forKey: "presale_session_id") } }
    var presaleDistId: String    { get { d.string(forKey: "presale_dist_id") ?? "0" } set { d.set(newValue, forKey: "presale_dist_id") } }
    var presaleSource: String    { get { d.string(forKey: "presale_source") ?? "bilibiliapp" } set { d.set(newValue, forKey: "presale_source") } }
    var presaleMsource: String   { get { d.string(forKey: "presale_msource") ?? "bilibiliapp" } set { d.set(newValue, forKey: "presale_msource") } }

    // ---------------- 监控页凭证 ----------------
    var favAccessKey: String { get { d.string(forKey: "fav_access_key") ?? "" } set { d.set(newValue, forKey: "fav_access_key") } }
    var favTicket: String    { get { d.string(forKey: "fav_ticket") ?? "" } set { d.set(newValue, forKey: "fav_ticket") } }
    var favMid: String       { get { d.string(forKey: "fav_mid") ?? "" } set { d.set(newValue, forKey: "fav_mid") } }
    var favSessionId: String { get { d.string(forKey: "fav_session_id") ?? "" } set { d.set(newValue, forKey: "fav_session_id") } }

    // ---------------- 商品池 ----------------
    func saveSavedItems(_ items: [SavedItem]) { d.set(try? JSONEncoder().encode(items), forKey: "saved_items") }
    var savedItems: [SavedItem] {
        get {
            guard let data = d.data(forKey: "saved_items"),
                  let v = try? JSONDecoder().decode([SavedItem].self, from: data) else { return [] }
            return v
        }
        set { saveSavedItems(newValue) }
    }

    func savePresaleItems(_ items: [PresaleItem]) { d.set(try? JSONEncoder().encode(items), forKey: "presale_items") }
    var presaleItems: [PresaleItem] {
        get {
            guard let data = d.data(forKey: "presale_items"),
                  let v = try? JSONDecoder().decode([PresaleItem].self, from: data) else { return [] }
            return v
        }
        set { savePresaleItems(newValue) }
    }

    // ---------------- 设置 ----------------
    var autoPay: Bool { get { d.bool(forKey: "auto_pay") } set { d.set(newValue, forKey: "auto_pay") } }
    var autoOrder: Bool { get { d.bool(forKey: "auto_order") } set { d.set(newValue, forKey: "auto_order") } }
    var orderIntervalMs: Int { get { d.object(forKey: "order_interval_ms") as? Int ?? 50 } set { d.set(newValue, forKey: "order_interval_ms") } }
    var orderJitterMs: Int { get { d.object(forKey: "order_jitter_ms") as? Int ?? 0 } set { d.set(newValue, forKey: "order_jitter_ms") } }
    var orderWindow: Int { get { d.object(forKey: "order_window") as? Int ?? 16 } set { d.set(newValue, forKey: "order_window") } }
    var presaleIntervalMs: Int { get { d.object(forKey: "presale_interval_ms") as? Int ?? 50 } set { d.set(newValue, forKey: "presale_interval_ms") } }
    var presaleLanes: Int { get { d.object(forKey: "presale_lanes") as? Int ?? 4 } set { d.set(newValue, forKey: "presale_lanes") } }
    var monitorIntervalMs: Int { get { d.object(forKey: "monitor_interval") as? Int ?? 5000 } set { d.set(newValue, forKey: "monitor_interval") } }
    var orderedIds: String { get { d.string(forKey: "ordered_ids") ?? "" } set { d.set(newValue, forKey: "ordered_ids") } }
}
