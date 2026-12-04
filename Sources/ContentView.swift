import SwiftUI

struct ContentView: View {
    @EnvironmentObject var store: AppStore

    var body: some View {
        TabView {
            NavigationStack { HomeView() }
                .tabItem { Label("站点", systemImage: "square.grid.2x2") }

            NavigationStack { SearchHomeView() }
                .tabItem { Label("搜索", systemImage: "magnifyingglass") }

            NavigationStack { LiveView() }
                .tabItem { Label("直播", systemImage: "dot.radiowaves.left.and.right") }

            NavigationStack { LibraryView() }
                .tabItem { Label("我的", systemImage: "person.crop.circle") }

            NavigationStack { SettingsView() }
                .tabItem { Label("设置", systemImage: "gearshape") }
        }
        .alert("出错了", isPresented: Binding(
            get: { store.lastError != nil },
            set: { if !$0 { store.lastError = nil } }
        )) {
            Button("好", role: .cancel) { store.lastError = nil }
        } message: {
            Text(store.lastError ?? "")
        }
    }
}

// MARK: - 首页：按仓分组展示站点

struct HomeView: View {
    @EnvironmentObject var store: AppStore
    @State private var showAdd = false

    var body: some View {
        List {
            if store.sites.isEmpty {
                Section {
                    VStack(alignment: .leading, spacing: 10) {
                        Text("还没有源配置").font(.headline)
                        Text("TVBox 是空壳，添加一个 JSON 配置后才会出现站点。支持单仓 `sites`、多仓 `urls` 和 `lives` 直播源。")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                    .padding(.vertical, 6)

                    Button {
                        showAdd = true
                    } label: {
                        Label("添加源配置", systemImage: "plus.circle.fill")
                    }
                }
            } else {
                ForEach(store.groupedSites()) { group in
                    Section {
                        ForEach(group.sites) { site in
                            NavigationLink {
                                CategoryView(site: site)
                            } label: {
                                SiteRow(site: site)
                            }
                            .disabled(!site.supported || !site.enabled)
                            .swipeActions(edge: .trailing) {
                                Button(role: .destructive) {
                                    store.removeSite(site)
                                } label: {
                                    Label("删除", systemImage: "trash")
                                }
                                Button {
                                    store.toggleEnabled(site)
                                } label: {
                                    Label(site.enabled ? "停用" : "启用",
                                          systemImage: site.enabled ? "pause.circle" : "play.circle")
                                }
                                .tint(site.enabled ? .orange : .green)
                            }
                        }
                    } header: {
                        HStack {
                            Text(group.name)
                            Spacer()
                            Text("\(group.sites.filter { $0.enabled }.count)/\(group.sites.count)")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
            }
        }
        .navigationTitle("TVBox")
        .toolbar {
            ToolbarItem(placement: .topBarLeading) {
                if !store.liveSources.isEmpty {
                    Label("\(store.liveSources.count) 个直播源", systemImage: "tv")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            ToolbarItem(placement: .topBarTrailing) {
                Button { showAdd = true } label: { Image(systemName: "plus") }
            }
        }
        .sheet(isPresented: $showAdd) {
            AddConfigView()
        }
    }
}

private struct SiteRow: View {
    let site: Site

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: site.supported ? "tv.fill" : "xmark.octagon")
                .foregroundStyle(site.supported ? Color.accentColor : Color.gray)
            VStack(alignment: .leading, spacing: 3) {
                Text(site.name).font(.headline).lineLimit(1)
                Text(site.supported ? (site.enabled ? "JSON 接口" : "已停用") : "XML 接口（暂不支持）")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            if !site.enabled {
                Image(systemName: "pause.circle").foregroundStyle(.orange)
            }
        }
    }
}

// MARK: - 添加配置

struct AddConfigView: View {
    @EnvironmentObject var store: AppStore
    @Environment(\.dismiss) private var dismiss

    @State private var urlText = ""
    @State private var jsonText = ""
    @State private var busy = false

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("https://example.com/config.json", text: $urlText)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .keyboardType(.URL)
                } header: {
                    Text("从网络地址导入")
                } footer: {
                    Text("单仓、多仓都行：多仓配置（含 urls 字段）会自动展开子仓，一次导入多个站点分组。")
                }

                Section {
                    Button {
                        Task { await loadFromURL() }
                    } label: {
                        if busy {
                            HStack { ProgressView(); Text("正在拉取…") }
                        } else {
                            Label("拉取并导入", systemImage: "arrow.down.circle")
                        }
                    }
                    .disabled(busy || urlText.trimmingCharacters(in: .whitespaces).isEmpty)
                }

                Section {
                    TextEditor(text: $jsonText)
                        .frame(minHeight: 150)
                        .font(.system(.footnote, design: .monospaced))
                } header: {
                    Text("或直接粘贴 JSON")
                } footer: {
                    Text("支持 {\"sites\":[…]} 与 {\"lives\":[…]}。纯多仓 {\"urls\":[…]} 请改用上面的地址方式导入。")
                }

                Section {
                    Button {
                        store.addConfig(fromJSON: jsonText)
                        if store.lastError == nil { dismiss() }
                    } label: {
                        Label("导入这段 JSON", systemImage: "doc.text")
                    }
                    .disabled(jsonText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
            .navigationTitle("添加源")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("取消") { dismiss() }
                }
            }
        }
    }

    private func loadFromURL() async {
        busy = true
        await store.addConfig(fromURL: urlText)
        busy = false
        if store.lastError == nil { dismiss() }
    }
}
