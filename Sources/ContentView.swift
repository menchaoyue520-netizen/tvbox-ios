import SwiftUI

struct ContentView: View {
    @EnvironmentObject var store: AppStore

    var body: some View {
        TabView {
            NavigationStack { SiteListView() }
                .tabItem { Label("站点", systemImage: "antenna.radiowaves.left.and.right") }

            NavigationStack { FavoritesView() }
                .tabItem { Label("收藏", systemImage: "heart") }

            NavigationStack { HistoryView() }
                .tabItem { Label("历史", systemImage: "clock") }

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

// MARK: - 站点列表

struct SiteListView: View {
    @EnvironmentObject var store: AppStore
    @State private var showAdd = false

    var body: some View {
        List {
            if store.sites.isEmpty {
                Section {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("还没有源配置").font(.headline)
                        Text("TVBox 本身是空壳，需要添加一个 JSON 源配置文件才能看到内容。")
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
                Section("站点") {
                    ForEach(store.sites) { site in
                        NavigationLink {
                            CategoryView(site: site)
                        } label: {
                            SiteRow(site: site, selected: store.selectedKey == site.key)
                        }
                        .disabled(!site.supported)
                    }
                }
            }
        }
        .navigationTitle("TVBox")
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    showAdd = true
                } label: {
                    Image(systemName: "plus")
                }
            }
        }
        .sheet(isPresented: $showAdd) {
            AddConfigView()
        }
    }
}

private struct SiteRow: View {
    let site: Site
    let selected: Bool

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "tv")
                .foregroundStyle(site.supported ? Color.accentColor : Color.gray)
            VStack(alignment: .leading, spacing: 3) {
                Text(site.name).font(.headline)
                Text(site.supported ? "JSON 接口" : "XML 接口（暂不支持）")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            if selected {
                Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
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
                    TextField("https://example.com/api.json", text: $urlText)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .keyboardType(.URL)
                } header: {
                    Text("从网络地址导入")
                } footer: {
                    Text("填一个 TVBox 格式的配置地址，形如 {\"sites\":[{...}]}。")
                }

                Section {
                    Button {
                        Task { await loadFromURL() }
                    } label: {
                        if busy {
                            HStack {
                                ProgressView()
                                Text("正在拉取…")
                            }
                        } else {
                            Label("拉取并导入", systemImage: "arrow.down.circle")
                        }
                    }
                    .disabled(busy || urlText.trimmingCharacters(in: .whitespaces).isEmpty)
                }

                Section {
                    TextEditor(text: $jsonText)
                        .frame(minHeight: 140)
                        .font(.system(.footnote, design: .monospaced))
                } header: {
                    Text("或直接粘贴 JSON")
                }

                Section {
                    Button {
                        store.addConfig(fromJSON: jsonText)
                        if store.lastError == nil { dismiss() }
                    } label: {
                        Label("导入这段 JSON", systemImage: "doc.text")
                    }
                    .disabled(jsonText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                } footer: {
                    Text("只建议导入你自己有权限使用的源。客户端不含任何影视资源。")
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
