//
//  ContentView.swift
//  三个 Tab：下单 / 监控 / 预售（对应 Android 版三个功能页）
//

import SwiftUI

struct ContentView: View {
    @StateObject private var engine = OrderEngine()

    var body: some View {
        TabView {
            OrderView(engine: engine)
                .tabItem { Label("下单", systemImage: "cart") }
            MonitorView(engine: engine)
                .tabItem { Label("监控", systemImage: "eye") }
            PresaleView(engine: engine)
                .tabItem { Label("预售", systemImage: "clock") }
        }
    }
}

// ------------------------------------------------------------------ 下单页
struct OrderView: View {
    @ObservedObject var engine: OrderEngine

    var body: some View {
        NavigationView {
            Form {
                Section("凭证") {
                    TextField("access_key", text: $engine.accessKey)
                    TextField("x-bili-ticket", text: $engine.ticket)
                    TextField("mid", text: $engine.mid)
                    TextField("distId", text: $engine.distId)
                    TextField("session_id", text: $engine.sessionId)
                }
                Section("商品") {
                    TextField("itemsId", text: $engine.itemsId)
                    TextField("skuId", text: $engine.skuId)
                    TextField("amount", text: $engine.amount)
                    HStack {
                        Text("间隔 ms")
                        TextField("50", value: $engine.intervalMs, format: .number)
                            .keyboardType(.numberPad)
                    }
                    Toggle("下单成功后拉起支付宝", isOn: $engine.autoPay)
                }
                Section("操作") {
                    HStack {
                        Button(engine.running ? "停止" : "开始") {
                            engine.running ? engine.stop() : engine.start()
                        }
                        Spacer()
                        Text(engine.running ? "运行中" : "空闲")
                            .foregroundColor(engine.running ? .green : .secondary)
                    }
                    Text(engine.statusLine).font(.caption).foregroundColor(.secondary)
                }
                Section("日志") {
                    ForEach(engine.logLines.reversed(), id: \.self) { line in
                        Text(line).font(.caption2).lineLimit(2)
                    }
                }
            }
            .navigationTitle("下单")
        }
    }
}

// ------------------------------------------------------------------ 预售页
struct PresaleView: View {
    @ObservedObject var engine: OrderEngine

    var body: some View {
        NavigationView {
            VStack(spacing: 12) {
                Text("预售页与下单页共用同一个 create 闸门（额度是账号 + IP 维度的，一份）")
                    .font(.footnote).foregroundColor(.secondary).padding(.horizontal)
                OrderView(engine: engine)
            }
            .navigationTitle("预售")
        }
    }
}

// ------------------------------------------------------------------ 监控页
struct MonitorView: View {
    @ObservedObject var engine: OrderEngine
    @State private var lines: [String] = []
    @State private var loading = false

    var body: some View {
        NavigationView {
            List {
                Section {
                    Button(loading ? "拉取中…" : "刷新收藏夹") {
                        Task { await load() }
                    }
                    Button("清空") { lines = [] }
                }
                Section("收藏夹（前 20 条）") {
                    if lines.isEmpty {
                        Text("—").foregroundColor(.secondary)
                    } else {
                        ForEach(lines, id: \.self) { Text($0).font(.caption) }
                    }
                }
            }
            .navigationTitle("监控")
        }
    }

    func load() async {
        loading = true
        let api = OrderAPI()
        let r = await api.favorites(accessKey: engine.accessKey, mid: engine.mid, ticket: engine.ticket)
        lines = r.isEmpty ? ["（空 / 失败：检查凭证是否填好）"] : r
        loading = false
    }
}
