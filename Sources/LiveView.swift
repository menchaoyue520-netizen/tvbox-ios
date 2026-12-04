import SwiftUI
import AVKit

// MARK: - 直播列表

struct LiveView: View {
    @EnvironmentObject var store: AppStore

    var body: some View {
        List {
            if store.liveSources.isEmpty {
                Section {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("还没有直播源").font(.headline)
                        Text("在「站点 → 添加源」里导入带 lives 字段的配置，直播频道会出现在这里。")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                    .padding(.vertical, 6)
                }
            } else {
                Section("直播源") {
                    ForEach(store.liveSources) { source in
                        NavigationLink {
                            LiveChannelListView(source: source)
                        } label: {
                            HStack(spacing: 10) {
                                Image(systemName: "dot.radiowaves.left.and.right")
                                    .foregroundStyle(.red)
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(source.name).font(.headline)
                                    Text("m3u / txt 频道列表").font(.caption).foregroundStyle(.secondary)
                                }
                            }
                        }
                    }
                }
                Section {
                    Text("直播频道多为第三方公开的 m3u 列表，播放地址失效很常见，遇到播不了换一个源试试。")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }
        }
        .navigationTitle("直播")
    }
}

// MARK: - 频道列表

struct LiveGroup: Identifiable {
    var name: String
    var channels: [LiveChannel]

    var id: String { name }
}

struct LiveChannelListView: View {
    let source: LiveSource

    @State private var channels: [LiveChannel] = []
    @State private var loading = true
    @State private var error: String?
    @State private var playing: LiveChannel?

    var body: some View {
        Group {
            if loading {
                VStack(spacing: 10) {
                    ProgressView()
                    Text("正在拉取频道…").font(.footnote).foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if let error {
                VStack(spacing: 10) {
                    Image(systemName: "wifi.exclamationmark").font(.largeTitle).foregroundStyle(.secondary)
                    Text(error).font(.footnote).foregroundStyle(.secondary)
                    Button("重试") { Task { await load() } }.buttonStyle(.bordered)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                List {
                    ForEach(groups) { group in
                        Section(group.name) {
                            ForEach(group.channels) { channel in
                                Button {
                                    playing = channel
                                } label: {
                                    HStack(spacing: 10) {
                                        Image(systemName: "tv").foregroundStyle(.secondary)
                                        Text(channel.name).lineLimit(1)
                                        Spacer()
                                        Image(systemName: "play.circle").foregroundStyle(.secondary)
                                    }
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                }
            }
        }
        .navigationTitle(source.name)
        .navigationBarTitleDisplayMode(.inline)
        .task { if channels.isEmpty { await load() } }
        .fullScreenCover(item: $playing) { channel in
            LivePlayerView(channel: channel)
        }
    }

    private var groups: [LiveGroup] {
        var order: [String] = []
        var buckets: [String: [LiveChannel]] = [:]
        for ch in channels {
            let key = ch.group.isEmpty ? "未分组" : ch.group
            if buckets[key] == nil {
                order.append(key)
                buckets[key] = []
            }
            buckets[key]?.append(ch)
        }
        return order.map { LiveGroup(name: $0, channels: buckets[$0] ?? []) }
    }

    private func load() async {
        loading = true
        do {
            channels = try await APIClient.shared.loadLiveChannels(source)
            error = channels.isEmpty ? "这个源没有解析出任何频道" : nil
        } catch {
            self.error = error.localizedDescription
        }
        loading = false
    }
}

// MARK: - 直播播放器

struct LivePlayerView: View {
    let channel: LiveChannel

    @Environment(\.dismiss) private var dismiss
    @StateObject private var model = PlayerModel()
    @State private var showBar = true
    @State private var fill = false

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            PlayerSurface(player: model.player, fill: fill).ignoresSafeArea()

            Color.clear
                .contentShape(Rectangle())
                .onTapGesture { showBar.toggle() }

            VStack {
                HStack(spacing: 12) {
                    Button {
                        dismiss()
                    } label: {
                        Image(systemName: "chevron.left").foregroundStyle(.white)
                    }
                    VStack(alignment: .leading, spacing: 2) {
                        Text(channel.name).font(.subheadline.bold()).foregroundStyle(.white).lineLimit(1)
                        Text(channel.group).font(.caption2).foregroundStyle(.white.opacity(0.7))
                    }
                    Spacer()
                    Button {
                        load()
                    } label: {
                        Image(systemName: "arrow.clockwise").foregroundStyle(.white)
                    }
                }
                .padding(.horizontal, 14)
                .padding(.top, 8)

                Spacer()

                if model.failed {
                    VStack(spacing: 8) {
                        Text("这个频道播不了").font(.footnote).foregroundStyle(.white.opacity(0.85))
                        Button("重试") { load() }.buttonStyle(.borderedProminent)
                    }
                }
            }
            .opacity(showBar ? 1 : 0)
        }
        .onAppear { load() }
        .onDisappear { model.stop() }
    }

    private func load() {
        guard let url = URL(string: channel.url) else { return }
        model.load(url: url, startAt: 0, speed: 1.0) {}
    }
}
