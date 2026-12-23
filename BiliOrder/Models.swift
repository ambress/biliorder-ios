//
//  Models.swift
//  iOS 版的数据模型（对齐 Android：SavedItem / PresaleItem / FavItem）
//

import Foundation

struct SavedItem: Identifiable, Codable, Equatable {
    var itemsId: Int64
    var skuId: Int64
    var amount: String
    var payTotal: String = ""
    var couponCode: String = ""
    var name: String = ""
    var isChecked: Bool = true

    var id: Int64 { itemsId }
}

struct PresaleItem: Identifiable, Codable, Equatable {
    var itemsId: Int64
    var skuId: Int64
    var price: String
    var frontAmount: String = "0"
    var name: String = ""
    var skuNum: Int = 1
    var shopId: String = "2233"
    var enabled: Bool = true

    var id: Int64 { itemsId }
    var displayName: String { name.isEmpty ? "itemsId=\(itemsId)" : name }
}

struct FavItem: Identifiable, Codable, Equatable {
    var itemsId: Int64
    var title: String = ""
    var price: String = ""
    var storeShowText: String = ""
    var storeItemStatus: Int = -1
    var isChecked: Bool = true
    var isOrdered: Bool = false
    var orderId: String? = nil

    var id: Int64 { itemsId }
}

/// 一次 confirm 的结果（对齐 Android ConfirmResult）
struct ConfirmResult {
    var success: Bool
    var signInfo: String = ""
    var couponCodeId: String = ""
    var message: String = ""
    var notifyPhone: String = ""
    /// 逐件定金（data.itemsList[].frontAmount），与请求 items 顺序对齐
    var frontAmounts: [String] = []
    var payTotalAmountAll: String = ""
}

struct OrderResult: Equatable {
    var success: Bool
    var orderId: String = ""
    var orderIds: [String] = []
    var message: String = ""
    var payInfo: String = ""
    var payChannelParam: String = ""

    func orderCount() -> Int { orderIds.count }
    var orderIdsText: String { orderIds.isEmpty ? "无订单号" : orderIds.joined(separator: " / ") }
}

/// 从抓包原文里解析出来的凭证
struct ParsedCredentials {
    var accessKey: String = ""
    var ticket: String = ""
    var mid: String = ""
    var sessionId: String = ""
    var distId: String = "0"
}
