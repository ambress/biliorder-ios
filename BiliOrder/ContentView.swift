//
//  ContentView.swift  —  三个 Tab：下单 / 监控 / 预售（对齐 Android 三个 Fragment）
//

import SwiftUI

struct ContentView: View {
    @StateObject private var order = OrderEngine()
    @StateObject private var monitor = MonitorEngine()
    @StateObject private var presale = PresaleEngine()

    var body: some View {
        TabView {
            OrderView(engine: order).tabItem { Label("下单", systemImage: "cart") }
            MonitorView(engine: monitor).tabItem { Label("监控", systemImage: "eye") }
            PresaleView(engine: presale).tabItem { Label("预售", systemImage: "clock") }
        }
    }
}

// ============================================================ 通用：粘贴抓包
struct RawSheet: View {
    @Binding var isPresented: Bool
    var title: String
    var onParse: (String) -> String?   // 返回错误信息（nil = 成功）

    @State private var raw = ""
    @State private var err = ""

    var body: some View {
        NavigationView {
            VStack {
                TextEditor(text: $raw).font(.caption2)
                    .border(Color.gray.opacity(0.3)).frame(minHeight: 220)
                Text(err).font(.caption).foregroundColor(.red)
                Button("解析并保存") {
                    if let e = onParse(raw) { err = e } else { isPresented = false }
                }.buttonStyle(.borderedProminent)
            }
            .padding()
            .navigationTitle(title)
            .toolbar { Button("取消") { isPresented = false } }
        }
    }
}

// ============================================================ 下单页
struct OrderView: View {
    @ObservedObject var engine: OrderEngine
    @State private var newItemsId = ""
    @State private var showImport = false
    @State private var showSettings = false

    var body: some View {
        NavigationView {
            VStack(spacing: 0) {
                HStack {
                    TextField("itemsId 或分享链接", text: $newItemsId).textFieldStyle(.roundedBorder)
                    Button("获取并保存") { engine.addItem(newItemsId); newItemsId = "" }
                }.padding(.horizontal)

                HStack {
                    Button(engine.running ? "停止" : "统一下单") {
                        engine.running ? engine.stop() : engine.start()
                    }.buttonStyle(.borderedProminent)
                    Button("导入凭证") { showImport = true }
                    Button("设置") { showSettings = true }
                    Spacer()
                }.padding()

                List {
                    ForEach(engine.items) { item in
                        VStack(alignment: .leading) {
                            HStack {
                                Button { engine.toggle(item) } label: {
                                    Image(systemName: item.isChecked ? "checkmark.square.fill" : "square")
                                }
                                Text(item.name.isEmpty ? "\(item.itemsId)" : item.name).lineLimit(1)
                                Spacer()
                                Text("¥\(item.amount)").font(.caption)
                            }
                            Text("itemsId=\(item.itemsId) skuId=\(item.skuId)").font(.caption2).foregroundColor(.secondary)
                            if let s = engine.itemStatus[item.itemsId] {
                                Text(s).font(.caption2).foregroundColor(.orange)
                            }
                        }
                        .swipeActions { Button(role: .destructive) { engine.remove(item) } label: { Text("删除") } }
                    }
                }

                ScrollView {
                    VStack(alignment: .leading) {
                        Text(CreateGate.shared.statusText()).font(.caption2).foregroundColor(.secondary)
                        ForEach(engine.logLines.suffix(30).reversed(), id: \.self) { l in
                            Text(l).font(.caption2).frame(maxWidth: .infinity, alignment: .leading)
                        }
                    }.padding(.horizontal)
                }.frame(height: 110)
            }
            .navigationTitle("下单")
            .sheet(isPresented: $showImport) {
                RawSheet(isPresented: $showImport, title: "粘贴下单抓包请求") { raw in
                    guard let c = ParseRequest.parseOrder(raw) else {
                        return "解析失败：需要请求行(含 access_key) + x-bili-ticket + x-bili-mid + body"
                    }
                    let st = Store.shared
                    st.orderAccessKey = c.accessKey
                    st.orderTicket = c.ticket
                    st.orderMid = c.mid
                    st.orderSessionId = c.sessionId
                    st.orderBodyTemplate = c.bodyTemplate
                    st.orderDistId = String(c.distId)
                    st.orderSource = c.source
                    st.orderMsource = c.msource
                    st.orderHeadersJson = (try? JSONSerialization.data(withJSONObject: c.headers))
                        .flatMap { String(data: $0, encoding: .utf8) } ?? "{}"
                    engine.appendLog("导入成功（含 \(c.headers.count) 个 Header）")
                    return nil
                }
            }
            .sheet(isPresented: $showSettings) { OrderSettingsView(engine: engine) }
        }
    }
}

struct OrderSettingsView: View {
    @ObservedObject var engine: OrderEngine
    @Environment(\.dismiss) var dismiss

    var body: some View {
        NavigationView {
            Form {
                Section("节拍") {
                    Stepper("发送间隔 \(engine.intervalMs)ms", value: $engine.intervalMs, in: 0...2000, step: 10)
                    Stepper("抖动 ±\(engine.jitterMs)ms", value: $engine.jitterMs, in: 0...500, step: 10)
                    Stepper("在途窗口 \(engine.window)", value: $engine.window, in: Pacing.MIN_IN_FLIGHT...Pacing.MAX_IN_FLIGHT)
                }
                Section("支付") {
                    Toggle("下单成功后自动拉起支付宝", isOn: $engine.autoPay)
                    Text("iOS 不支持无障碍自动输入支付宝密码（系统禁止跨 App 注入），密码需手动输入")
                        .font(.caption2).foregroundColor(.secondary)
                }
            }
            .navigationTitle("设置")
            .toolbar { Button("完成") {
                Store.shared.orderIntervalMs = engine.intervalMs
                Store.shared.orderJitterMs = engine.jitterMs
                Store.shared.orderWindow = engine.window
                Store.shared.autoPay = engine.autoPay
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
    @State private var showSettings = false

    var body: some View {
        NavigationView {
            VStack(spacing: 0) {
                HStack {
                    TextField("itemsId 或分享链接（可一次粘多个）", text: $newLink).textFieldStyle(.roundedBorder)
                    Button("加入商品池") {
                        let tokens = newLink.split(whereSeparator: { ",，;；\n\r\t ".contains($0) })
                        for t in tokens { engine.addItem(String(t)) }
                        newLink = ""
                    }
                }.padding(.horizontal)

                HStack {
                    Button(engine.running ? "停止" : "开始抢购") {
                        engine.running ? engine.stop() : engine.start()
                    }.buttonStyle(.borderedProminent)
                    Button("导入预售凭证") { showImport = true }
                    Button("设置") { showSettings = true }
                    Spacer()
                }.padding()

                Text(engine.statusLine).font(.caption).padding(.horizontal)

                HStack {
                    Toggle("成单后自动跳转支付宝", isOn: $engine.autoPay).font(.caption)
                    Spacer()
                }.padding(.horizontal)
                    .onChange(of: engine.autoPay) { v in Store.shared.presaleAutoPay = v }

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
                    }.onDelete { idx in engine.items.remove(atOffsets: idx); engine.save() }
                }

                ScrollView {
                    VStack(alignment: .leading) {
                        ForEach(engine.logLines.suffix(30).reversed(), id: \.self) { l in
                            Text(l).font(.caption2).frame(maxWidth: .infinity, alignment: .leading)
                        }
                    }.padding(.horizontal)
                }.frame(height: 110)
            }
            .navigationTitle("预售")
            .sheet(isPresented: $showImport) {
                RawSheet(isPresented: $showImport, title: "粘贴预售抓包请求") { raw in
                    guard let c = ParseRequest.parsePresale(raw) else {
                        return "解析失败：需要请求行(含 access_key) + x-bili-ticket + x-bili-mid"
                    }
                    let st = Store.shared
                    st.presaleAccessKey = c.accessKey
                    st.presaleTicket = c.ticket
                    st.presaleMid = c.mid
                    st.presaleSessionId = c.sessionId
                    st.presaleDistId = String(c.distId)
                    st.presaleSource = c.source
                    st.presaleMsource = c.msource
                    st.presaleHeadersJson = (try? JSONSerialization.data(withJSONObject: c.headers))
                        .flatMap { String(data: $0, encoding: .utf8) } ?? "{}"
                    engine.log("预售凭证已保存 mid=\(c.mid)，含 \(c.headers.count) 个 Header")
                    return nil
                }
            }
            .sheet(isPresented: $showSettings) { PresaleSettingsView(engine: engine) }
        }
    }
}

struct PresaleSettingsView: View {
    @ObservedObject var engine: PresaleEngine
    @Environment(\.dismiss) var dismiss

    var body: some View {
        NavigationView {
            Form {
                Section("节拍") {
                    Stepper("出发间隔 \(engine.intervalMs)ms", value: $engine.intervalMs, in: 0...1000, step: 10)
                    Stepper("confirm 探测路数 \(engine.lanes)", value: $engine.lanes, in: ProbePump.MIN_LANES...ProbePump.MAX_LANES)
                }
                Section("支付") {
                    Toggle("成单后自动跳转支付宝", isOn: $engine.autoPay)
                }
            }
            .navigationTitle("预售设置")
            .toolbar { Button("完成") {
                Store.shared.presaleIntervalMs = engine.intervalMs
                Store.shared.presaleLanes = ProbePump.clampLanes(engine.lanes)
                Store.shared.presaleAutoPay = engine.autoPay
                dismiss()
            } }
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
                            Text("itemsId=\(f.itemsId) 价=\(f.price) 状态=\(f.storeItemStatus) \(f.storeShowText)\(f.isOrdered ? " 已下单" : "")")
                                .font(.caption2).foregroundColor(.secondary)
                        }
                    }
                }

                ScrollView {
                    VStack(alignment: .leading) {
                        ForEach(engine.logLines.suffix(20).reversed(), id: \.self) { l in
                            Text(l).font(.caption2).frame(maxWidth: .infinity, alignment: .leading)
                        }
                    }.padding(.horizontal)
                }.frame(height: 100)
            }
            .navigationTitle("监控")
            .sheet(isPresented: $showImport) {
                RawSheet(isPresented: $showImport, title: "粘贴监控抓包请求") { raw in
                    guard let c = ParseRequest.parseFav(raw) else {
                        return "解析失败：需要请求行(含 access_key) + x-bili-ticket + x-bili-mid"
                    }
                    let st = Store.shared
                    st.favAccessKey = c.accessKey
                    st.favTicket = c.ticket
                    st.favMid = c.mid
                    st.favSessionId = c.sessionId
                    engine.log("监控凭证已保存 mid=\(c.mid)")
                    return nil
                }
            }
            .onChange(of: engine.intervalMs) { v in Store.shared.monitorIntervalMs = v }
            .onChange(of: engine.autoOrder) { v in Store.shared.autoOrder = v }
        }
    }
}
