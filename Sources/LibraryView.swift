import SwiftUI

// MARK: - 收藏

struct FavoritesView: View {
    @EnvironmentObject var store: AppStore

    var body: some View {
        List {
            if store.favorites.isEmpty {
                Section {
                    Text("还没有收藏，进详情页点右上角的心形。")
                        .foregroundStyle(.secondary)
                }
            } else {
                Section("\(store.favorites.count) 部") {
                    ForEach(store.favorites) { saved in
                        NavigationLink {
                            DetailView(site: saved.site, item: saved.item)
                        } label: {
                            VideoRow(item: saved.item)
                        }
                    }
                    .onDelete { offsets in
                        store.favorites.remove(atOffsets: offsets)
                        store.lastError = nil
                    }
                }
            }
        }
        .navigationTitle("收藏")
        .toolbar {
            if !store.favorites.isEmpty {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("清空", role: .destructive) { store.clearFavorites() }
                }
            }
        }
    }
}

// MARK: - 历史

struct HistoryView: View {
    @EnvironmentObject var store: AppStore

    var body: some View {
        List {
            if store.history.isEmpty {
                Section {
                    Text("播放过的影片会出现在这里，最多保留 100 条。")
                        .foregroundStyle(.secondary)
                }
            } else {
                Section("最近播放") {
                    ForEach(store.history) { saved in
                        NavigationLink {
                            DetailView(site: saved.site, item: saved.item)
                        } label: {
                            HStack(spacing: 12) {
                                VideoRow(item: saved.item)
                                Spacer(minLength: 0)
                                Text(saved.savedAt, format: .dateTime.month().day().hour().minute())
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                }
            }
        }
        .navigationTitle("历史")
        .toolbar {
            if !store.history.isEmpty {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("清空", role: .destructive) { store.clearHistory() }
                }
            }
        }
    }
}

// MARK: - 设置

struct SettingsView: View {
    @EnvironmentObject var store: AppStore
    @State private var confirmReset = false

    var body: some View {
        Form {
            Section("当前配置") {
                if store.sites.isEmpty {
                    Text("未添加").foregroundStyle(.secondary)
                } else {
                    LabeledContent("站点数", value: "\(store.sites.count)")
                    if !store.configSource.isEmpty {
                        VStack(alignment: .leading, spacing: 6) {
                            Text("来源").font(.caption).foregroundStyle(.secondary)
                            Text(store.configSource)
                                .font(.system(.caption, design: .monospaced))
                                .textSelection(.enabled)
                        }
                    }
                }
            }

            Section("数据") {
                Button("清空站点配置", role: .destructive) { confirmReset = true }
                Button("清空收藏", role: .destructive) { store.clearFavorites() }
                Button("清空播放历史", role: .destructive) { store.clearHistory() }
            }

            Section("说明") {
                Text("本客户端不含任何影视内容，只负责读取你导入的 JSON 接口并播放 m3u8 / mp4 直链。")
                    .font(.footnote)
                Text("用免费 Apple ID 侧载，App 有效期为 7 天，过期需要用同一个账号重新签名安装；同一时间最多 3 个自签应用。")
                    .font(.footnote)
                Text("请只使用你自己有权访问的源，不要导入来源不明的影视接口。")
                    .font(.footnote)
            }

            Section("版本") {
                LabeledContent("TVBox iOS", value: "1.0")
            }
        }
        .navigationTitle("设置")
        .confirmationDialog("清空所有站点配置？", isPresented: $confirmReset, titleVisibility: .visible) {
            Button("清空", role: .destructive) { store.removeAllSites() }
            Button("取消", role: .cancel) {}
        } message: {
            Text("收藏和历史会保留。")
        }
    }
}
