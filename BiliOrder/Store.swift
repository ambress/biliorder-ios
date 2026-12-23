//
//  Store.swift  —  UserDefaults 持久化（逐键对齐 Android PrefsHelper）
//

import Foundation

final class Store {
    static let shared = Store()
    private let d = UserDefaults.standard

    // ================= 下单页凭证 =================
    var orderAccessKey: String { get { d.string(forKey: "order_access_key") ?? "" } set { d.set(newValue, forKey: "order_access_key") } }
    var orderTicket: String    { get { d.string(forKey: "order_ticket") ?? "" } set { d.set(newValue, forKey: "order_ticket") } }
    var orderMid: String       { get { d.string(forKey: "order_mid") ?? "" } set { d.set(newValue, forKey: "order_mid") } }
    var orderSessionId: String { get { d.string(forKey: "order_session_id") ?? "82ff13fa" } set { d.set(newValue, forKey: "order_session_id") } }
    var orderBodyTemplate: String { get { d.string(forKey: "order_body_template") ?? "" } set { d.set(newValue, forKey: "order_body_template") } }
    var orderDistId: String {
        get {
            let v = d.string(forKey: "order_dist_id") ?? "0"
            if v == "-1" { return "0" }
            return v
        }
        set { d.set(newValue, forKey: "order_dist_id") }
    }
    var orderSource: String  { get { d.string(forKey: "order_source") ?? "bilibiliapp" } set { d.set(newValue, forKey: "order_source") } }
    var orderMsource: String { get { d.string(forKey: "order_msource") ?? "bilibiliapp" } set { d.set(newValue, forKey: "order_msource") } }
    var orderHeadersJson: String { get { d.string(forKey: "order_headers") ?? "" } set { d.set(newValue, forKey: "order_headers") } }

    /// 与 Android hasOrderCredential 同口径：access_key + ticket + bodyTemplate 都有才算有凭证
    var hasOrderCredential: Bool {
        !orderAccessKey.isEmpty && !orderTicket.isEmpty && !orderBodyTemplate.isEmpty
    }

    // ================= 监控页凭证 =================
    var favAccessKey: String { get { d.string(forKey: "fav_access_key") ?? "" } set { d.set(newValue, forKey: "fav_access_key") } }
    var favTicket: String    { get { d.string(forKey: "fav_ticket") ?? "" } set { d.set(newValue, forKey: "fav_ticket") } }
    var favMid: String       { get { d.string(forKey: "fav_mid") ?? "" } set { d.set(newValue, forKey: "fav_mid") } }
    var favSessionId: String { get { d.string(forKey: "fav_session_id") ?? "82ff13fa" } set { d.set(newValue, forKey: "fav_session_id") } }
    var favHeadersJson: String { get { d.string(forKey: "fav_headers") ?? "" } set { d.set(newValue, forKey: "fav_headers") } }
    var hasFavCredential: Bool { !favAccessKey.isEmpty && !favTicket.isEmpty && !favMid.isEmpty }

    // ================= 预售页凭证（与下单页完全独立） =================
    var presaleAccessKey: String { get { d.string(forKey: "presale_access_key") ?? "" } set { d.set(newValue, forKey: "presale_access_key") } }
    var presaleTicket: String    { get { d.string(forKey: "presale_ticket") ?? "" } set { d.set(newValue, forKey: "presale_ticket") } }
    var presaleMid: String       { get { d.string(forKey: "presale_mid") ?? "" } set { d.set(newValue, forKey: "presale_mid") } }
    var presaleSessionId: String { get { d.string(forKey: "presale_session_id") ?? "82ff13fa" } set { d.set(newValue, forKey: "presale_session_id") } }
    var presaleDistId: String {
        get {
            let v = d.string(forKey: "presale_dist_id") ?? "0"
            return v == "-1" ? "0" : v
        }
        set { d.set(newValue, forKey: "presale_dist_id") }
    }
    var presaleSource: String  { get { d.string(forKey: "presale_source") ?? "bilibiliapp" } set { d.set(newValue, forKey: "presale_source") } }
    var presaleMsource: String { get { d.string(forKey: "presale_msource") ?? "bilibiliapp" } set { d.set(newValue, forKey: "presale_msource") } }
    var presaleHeadersJson: String { get { d.string(forKey: "presale_headers") ?? "" } set { d.set(newValue, forKey: "presale_headers") } }

    var hasPresaleCredential: Bool {
        !presaleAccessKey.isEmpty && !presaleTicket.isEmpty && !presaleMid.isEmpty
    }

    // ================= 商品池 / 收藏夹 =================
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

    var orderedIds: String { get { d.string(forKey: "ordered_ids") ?? "" } set { d.set(newValue, forKey: "ordered_ids") } }
    var uncheckedIds: String { get { d.string(forKey: "unchecked_ids") ?? "" } set { d.set(newValue, forKey: "unchecked_ids") } }

    // ================= 设置 =================
    var paySchemeFirst: Bool { get { d.bool(forKey: "pay_scheme_first") } set { d.set(newValue, forKey: "pay_scheme_first") } }
    var debugLogVerbose: Bool { get { d.bool(forKey: "debug_log_verbose") } set { d.set(newValue, forKey: "debug_log_verbose") } }
    var autoPay: Bool {
        get {
            if let v = d.object(forKey: "auto_pay") as? Bool { return v }
            return true   // 对齐 Android：PrefsHelper.getBoolean(KEY_AUTO_PAY, true) 默认 true
        }
        set { d.set(newValue, forKey: "auto_pay") }
    }
    var autoOrder: Bool { get { d.bool(forKey: "auto_order") } set { d.set(newValue, forKey: "auto_order") } }
    var orderIntervalMs: Int { get { d.object(forKey: "order_interval_ms") as? Int ?? 50 } set { d.set(newValue, forKey: "order_interval_ms") } }
    var orderJitterMs: Int { get { d.object(forKey: "order_jitter_ms") as? Int ?? 0 } set { d.set(newValue, forKey: "order_jitter_ms") } }
    var orderWindow: Int { get { d.object(forKey: "order_window") as? Int ?? 16 } set { d.set(newValue, forKey: "order_window") } }
    var presaleIntervalMs: Int { get { d.object(forKey: "presale_interval_ms") as? Int ?? 50 } set { d.set(newValue, forKey: "presale_interval_ms") } }
    var presaleLanes: Int { get { d.object(forKey: "presale_lanes") as? Int ?? 4 } set { d.set(newValue, forKey: "presale_lanes") } }
    var presaleAutoPay: Bool {
        get {
            if let v = d.object(forKey: "presale_auto_pay") as? Bool { return v }
            return true   // 默认 true：对齐 Android 预售页成单后无条件拉起支付宝
        }
        set { d.set(newValue, forKey: "presale_auto_pay") }
    }
    var monitorIntervalMs: Int { get { d.object(forKey: "monitor_interval") as? Int ?? 5000 } set { d.set(newValue, forKey: "monitor_interval") } }

    // ================= 支付 =================
    var payzone: String { get { d.string(forKey: "payzone_cookie") ?? "" } set { d.set(newValue, forKey: "payzone_cookie") } }

    // ================= 自动支付（Android 无障碍用的开关与密码，iOS 里保留规则与状态） =================
    var autoConfirmPay: Bool { get { d.bool(forKey: "auto_confirm_pay") } set { d.set(newValue, forKey: "auto_confirm_pay") } }
    var autoPayPasswordRaw: String { get { d.string(forKey: "auto_pay_password") ?? "" } set { d.set(newValue, forKey: "auto_pay_password") } }
}
