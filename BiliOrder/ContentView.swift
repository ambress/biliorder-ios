//
//  ContentView.swift  —  三个 Tab：下单 / 监控 / 预售（对齐 Android 三页）
//

import SwiftUI

struct ContentView: View {
    @StateObject private var order = OrderEngine()
    @StateObject private var monitor = MonitorEngine()
    @StateObject private var presale = PresaleEngine()

    var body: some View {
        TabView {
            OrderView(engine: order)
                .tabItem { Label("下单", systemImage: "cart") }
            MonitorView(engine: monitor)
                .tabItem { Label("监控", systemImage: "eye") }
            PresaleView(engine: presale)
                .tabItem { Label("预售", systemImage: "clock") }
        }
    }
}

// ============================================================ 通用：导入凭证
struct ImportSheet: View {
    @Binding var isPresented: Bool
    var kind: String            // "订单" / "监控"
    var onParsed: (ParsedCredentials) -> Void

    @State private var raw = ""
    @State private var tip = ""

    var body: some View {
        NavigationView {
            VStack {
                TextEditor(text: $raw)
                    .font(.caption)
                    .border(Color.gray.opacity(0.3))
                    .frame(minHeight: 200)
                Text(tip).font(.caption).foregroundColor(.red)
                Button("解析并保存") {
                    if let c = ParseRequest.parse(raw) {
                        onParsed(c)
                        isPresented = false
                    } else {
                        tip = "解析失败：需要包含请求行（含 access_key）与 x-bili-ticket / x-bili-mid"
                    }
                }
                .buttonStyle(.borderedProminent)
            }
            .padding()
            .navigationTitle("导入\(kind)凭证")
            .toolbar { Button("取消") { isPresented = false } }
        }
    }
}

// ============================================================ 下单页
struct OrderView: View {
    @ObservedObject var engine: OrderEngine
    @State private var showImport = false
    @State private var newItemsId = ""
    @State private var showSettings = false

    var body: some View {
        NavigationView {
            VStack(spacing: 0) {
                HStack {
                    TextField("输入 itemsId 或分享链接", text: $newItemsId)
                        .textFieldStyle(.roundedBorder)
                    Button("添加") {
                        engine.addItem(itemsIdText: newItemsId)
                        newItemsId = ""
                    }
                }
                .padding(.horizontal)

                HStack {
                    Button(engine.running ? "停止" : "开始撞单") {
                        engine.running ? engine.stop() : engine.start()
                    }
                    .buttonStyle(.borderedProminent)
                    Spacer()
                    Button("导入凭证") { showImport = true }
                    Button("设置") { showSettings = true }
                }
                .padding()

                List {
                    ForEach(engine.items) { item in
                        VStack(alignment: .leading) {
                            HStack {
                                Button(action: { engine.toggle(item) }) {
                                    Image(systemName: item.isChecked ? "checkmark.square.fill" : "square")
                                }
                                Text(item.name.isEmpty ? "\(item.itemsId)" : item.name).lineLimit(1)
                                Spacer()
                                Text("¥\(item.amount)").font(.caption)
                            }
                            Text("itemsId=\(item.itemsId) skuId=\(item.skuId)").font(.caption2).foregroundColor(.secondary)
                            if let s = engine.status[item.itemsId] {
                                Text(s).font(.caption2).foregroundColor(.orange)
                            }
                        }
                        .swipeActions { Button(role: .destructive) { engine.remove(item) } label: { Text("删除") } }
                    }
                }

                ScrollView {
                    VStack(alignment: .leading) {
                        Text(CreateGate.shared.statusText()).font(.caption2).foregroundColor(.secondary)
                        ForEach(engine.logLines.suffix(30).reversed(), id: \.self) { line in
                            Text(line).font(.caption2).frame(maxWidth: .infinity, alignment: .leading)
                        }
                    }.padding(.horizontal)
                }
                .frame(height: 120)
            }
            .navigationTitle("下单")
            .sheet(isPresented: $showImport) {
                ImportSheet(isPresented: $showImport, kind: "订单") { c in
                    let st = Store.shared
                    st.orderAccessKey = c.accessKey
                    st.orderTicket = c.ticket
                    st.orderMid = c.mid
                    if !c.sessionId.isEmpty { st.orderSessionId = c.sessionId }
                    st.orderDistId = c.distId
                    engine.appendLog("凭证已保存 mid=\(c.mid)")
                }
            }
            .sheet(isPresented: $showSettings) { OrderSettingsView() }
        }
    }
}

struct OrderSettingsView: View {
    @State private var interval = Store.shared.orderIntervalMs
    @State private var jitter = Store.shared.orderJitterMs
    @State private var window = Store.shared.orderWindow
    @State private var autoPay = Store.shared.autoPay
    @Environment(\.dismiss) var dismiss

    var body: some View {
        NavigationView {
            Form {
                Section("节拍") {
                    Stepper("发送间隔 \(interval)ms", value: $interval, in: 0...2000, step: 10)
                    Stepper("抖动 ±\(jitter)ms", value: $jitter, in: 0...500, step: 10)
                    Stepper("在途窗口 \(window)", value: $window, in: 1...32)
                }
                Section("支付") {
                    Toggle("下单成功后拉起支付宝", isOn: $autoPay)
                }
            }
            .navigationTitle("设置")
            .toolbar { Button("完成") {
                let st = Store.shared
                st.orderIntervalMs = interval; st.orderJitterMs = jitter
                st.orderWindow = window; st.autoPay = autoPay
                dismiss()
            } }
        }
    }
}

// ============================================================ 预售页
struct PresaleView: View {
    @ObservedObject var engine: PresaleEngine
    @State private var newLink = ""
    @State private var showImport = false

    var body: some View {
        NavigationView {
            VStack(spacing: 0) {
                HStack {
                    TextField("itemsId 或分享链接", text: $newLink).textFieldStyle(.roundedBorder)
                    Button("加入商品池") { engine.addItem(newLink); newLink = "" }
                }.padding(.horizontal)

                HStack {
                    Button(engine.running ? "停止" : "开始抢购") {
                        engine.running ? engine.stop() : engine.start()
                    }.buttonStyle(.borderedProminent)
                    Button("导入预售凭证") { showImport = true }
                    Spacer()
                }.padding()

                Text(engine.statusLine).font(.caption).padding(.horizontal)

                List {
                    ForEach($engine.items) { $item in
                        VStack(alignment: .leading) {
                            HStack {
                                Toggle("", isOn: $item.enabled).labelsHidden()
                                Text(item.displayName).lineLimit(1)
                                Spacer()
                                Text("¥\(item.price)").font(.caption)
                            }
                            Text("itemsId=\(item.itemsId) skuId=\(item.skuId) 定金 \(item.frontAmount)")
                                .font(.caption2).foregroundColor(.secondary)
                        }
                    }
                    .onDelete { idx in engine.items.remove(atOffsets: idx); engine.save() }
                }

                ScrollView {
                    VStack(alignment: .leading) {
                        ForEach(engine.logLines.suffix(30).reversed(), id: \.self) { line in
                            Text(line).font(.caption2).frame(maxWidth: .infinity, alignment: .leading)
                        }
                    }.padding(.horizontal)
                }.frame(height: 120)
            }
            .navigationTitle("预售")
            .sheet(isPresented: $showImport) {
                ImportSheet(isPresented: $showImport, kind: "预售") { c in
                    let st = Store.shared
                    st.presaleAccessKey = c.accessKey
                    st.presaleTicket = c.ticket
                    st.presaleMid = c.mid
                    if !c.sessionId.isEmpty { st.presaleSessionId = c.sessionId }
                    st.presaleDistId = c.distId
                    engine.log("预售凭证已保存 mid=\(c.mid)")
                }
            }
        }
    }
}

// ============================================================ 监控页
struct MonitorView: View {
    @ObservedObject var engine: MonitorEngine
    @State private var showImport = false

    var body: some View {
        NavigationView {
            VStack(spacing: 0) {
                HStack {
                    Stepper("间隔 \(engine.intervalMs)ms", value: $engine.intervalMs, in: 1000...60000, step: 1000)
                    Toggle("有货自动下单", isOn: $engine.autoOrder)
                }.padding(.horizontal)

                HStack {
                    Button(engine.running ? "停止监控" : "开始监控") {
                        engine.running ? engine.stop() : engine.start()
                    }.buttonStyle(.borderedProminent)
                    Button("导入监控凭证") { showImport = true }
                    Spacer()
                }.padding()

                List {
                    ForEach(engine.favs) { f in
                        VStack(alignment: .leading) {
                            Text(f.title).lineLimit(1)
                            Text("itemsId=\(f.itemsId) 价=\(f.price) 状态=\(f.storeItemStatus) \(f.storeShowText)")
                                .font(.caption2).foregroundColor(.secondary)
                        }
                    }
                }

                ScrollView {
                    VStack(alignment: .leading) {
                        ForEach(engine.logLines.suffix(20).reversed(), id: \.self) { line in
                            Text(line).font(.caption2).frame(maxWidth: .infinity, alignment: .leading)
                        }
                    }.padding(.horizontal)
                }.frame(height: 100)
            }
            .navigationTitle("监控")
            .sheet(isPresented: $showImport) {
                ImportSheet(isPresented: $showImport, kind: "监控") { c in
                    let st = Store.shared
                    st.favAccessKey = c.accessKey
                    st.favTicket = c.ticket
                    st.favMid = c.mid
                    if !c.sessionId.isEmpty { st.favSessionId = c.sessionId }
                    engine.log("监控凭证已保存 mid=\(c.mid)")
                }
            }
            .onChange(of: engine.intervalMs) { v in Store.shared.monitorIntervalMs = v }
            .onChange(of: engine.autoOrder) { v in Store.shared.autoOrder = v }
        }
    }
}
