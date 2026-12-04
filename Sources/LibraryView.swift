import SwiftUI

// MARK: - 我的（收藏 / 历史）

struct LibraryView: View {
    @EnvironmentObject var store: AppStore
    @State private var tab = 0

    var body: some View {
        VStack(spacing: 0) {
            Picker("", selection: $tab) {
                Text("收藏 \(store.favorites.count)").tag(0)
                Text("历史 \(store.history.count)").tag(1)
            }
            .pickerStyle(.segmented)
            .padding(.horizontal)
            .padding(.vertical, 8)

            List {
                if tab == 0 {
                    if store.favorites.isEmpty {
                        Section {
                            Text("还没有收藏，详情页右上角点心形即可。").foregroundStyle(.secondary)
                        }
                    } else {
                        Section {
                            ForEach(store.favorites) { saved in
                                NavigationLink {
                                    DetailView(site: saved.site, item: saved.item)
                                } label: {
                                    SavedRow(saved: saved, showTime: false)
                                }
                            }
                            .onDelete { offsets in
                                store.favorites.remove(atOffsets: offsets)
                                store.save()
                            }
                        }
                    }
                } else {
                    if store.history.isEmpty {
                        Section {
                            Text("播放过的影片会出现在这里，最多 100 条。").foregroundStyle(.secondary)
                        }
                    } else {
                        Section {
                            ForEach(store.history) { saved in
                                NavigationLink {
                                    DetailView(site: saved.site, item: saved.item)
                                } label: {
                                    SavedRow(saved: saved, showTime: true)
                                }
                            }
                            .onDelete { offsets in
                                for offset in offsets {
                                    store.removeHistory(store.history[offset])
                                }
                            }
                        }
                    }
                }
            }
        }
        .navigationTitle("我的")
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    if tab == 0 {
                        Button("清空收藏", role: .destructive) { store.clearFavorites() }
                    } else {
                        Button("清空历史", role: .destructive) { store.clearHistory() }
                    }
                } label: {
                    Image(systemName: "ellipsis.circle")
                }
            }
        }
    }
}

private struct SavedRow: View {
    let saved: SavedItem
    let showTime: Bool
    @EnvironmentObject private var store: AppStore

    var body: some View {
        HStack(spacing: 12) {
            AsyncImage(url: URL(string: saved.item.pic)) { phase in
                switch phase {
                case .success(let image):
                    image.resizable().scaledToFill()
                default:
                    ZStack {
                        Color.gray.opacity(0.15)
                        Image(systemName: "photo").foregroundStyle(.secondary)
                    }
                }
            }
            .frame(width: 46, height: 64)
            .clipShape(RoundedRectangle(cornerRadius: 6))

            VStack(alignment: .leading, spacing: 4) {
                Text(saved.item.name).font(.subheadline.bold()).lineLimit(1)
                HStack(spacing: 6) {
                    Text(saved.site.name).font(.caption2).foregroundStyle(.secondary).lineLimit(1)
                    if showTime {
                        Text(saved.savedAt, format: .dateTime.month().day().hour().minute())
                            .font(.caption2).foregroundStyle(.secondary)
                    }
                }
                if let p = store.progress(for: saved.item), p.fraction > 0.02 {
                    HStack(spacing: 6) {
                        ProgressView(value: p.fraction).progressViewStyle(.linear).tint(.green)
                        Text("\(Int(p.fraction * 100))%").font(.caption2).foregroundStyle(.secondary)
                    }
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
            Section("播放") {
                Toggle("自动下一集", isOn: Binding(
                    get: { store.autoNextEpisode },
                    set: { store.autoNextEpisode = $0; store.save() }
                ))
                Toggle("记住播放进度", isOn: Binding(
                    get: { store.resumePlayback },
                    set: { store.resumePlayback = $0; store.save() }
                ))
                Picker("默认倍速", selection: Binding(
                    get: { store.defaultSpeed },
                    set: { store.defaultSpeed = $0; store.save() }
                )) {
                    Text("0.75x").tag(0.75)
                    Text("1.0x").tag(1.0)
                    Text("1.25x").tag(1.25)
                    Text("1.5x").tag(1.5)
                    Text("2.0x").tag(2.0)
                }
            }

            Section("当前配置") {
                if store.sites.isEmpty && store.liveSources.isEmpty {
                    Text("未添加").foregroundStyle(.secondary)
                } else {
                    LabeledContent("站点", value: "\(store.sites.count)")
                    LabeledContent("已启用", value: "\(store.enabledSites().count)")
                    LabeledContent("直播源", value: "\(store.liveSources.count)")
                    if !store.repos.isEmpty {
                        LabeledContent("仓库", value: "\(store.repos.count)")
                    }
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
                Button("清空站点与直播配置", role: .destructive) { confirmReset = true }
                Button("清空收藏", role: .destructive) { store.clearFavorites() }
                Button("清空播放历史", role: .destructive) { store.clearHistory() }
                Button("清空播放进度", role: .destructive) {
                    store.progress = [:]
                    store.save()
                }
            }

            Section("说明") {
                Text("本客户端不含任何影视内容与直播源，只负责读取你导入的配置并播放 m3u8 / mp4 直链。")
                    .font(.footnote)
                Text("支持单仓 sites、多仓 urls、直播 lives；不支持需要 jar 插件解析的 spider 源（iOS 无法动态加载）。")
                    .font(.footnote)
                Text("用免费 Apple ID 侧载，有效期 7 天，到期用同一个账号重签即可，数据保留。")
                    .font(.footnote)
            }

            Section("版本") {
                LabeledContent("TVBox iOS", value: "2.0")
            }
        }
        .navigationTitle("设置")
        .confirmationDialog("清空所有站点与直播配置？", isPresented: $confirmReset, titleVisibility: .visible) {
            Button("清空", role: .destructive) { store.removeAllSites() }
            Button("取消", role: .cancel) {}
        } message: {
            Text("收藏、历史和播放进度会保留。")
        }
    }
}
