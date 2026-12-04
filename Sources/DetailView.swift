import SwiftUI

struct PlayTarget: Identifiable {
    var id: Int
}

struct DetailView: View {
    let site: Site
    let item: VideoItem

    @EnvironmentObject var store: AppStore
    @State private var detail: VideoDetail?
    @State private var loading = true
    @State private var error: String?
    @State private var target: PlayTarget?

    private let columns = [GridItem(.adaptive(minimum: 78), spacing: 8)]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                header

                if loading {
                    HStack(spacing: 10) { ProgressView(); Text("加载详情…").foregroundStyle(.secondary) }
                        .padding(.horizontal)
                } else if let error {
                    VStack(alignment: .leading, spacing: 8) {
                        Text(error).font(.footnote).foregroundStyle(.secondary)
                        Button("重试") { Task { await load() } }
                            .buttonStyle(.bordered)
                    }
                    .padding(.horizontal)
                } else if let detail {
                    if let p = store.progress(for: item), p.fraction > 0.02, !detail.episodes.isEmpty {
                        Button {
                            target = PlayTarget(id: min(p.episodeIndex, detail.episodes.count - 1))
                        } label: {
                            HStack(spacing: 8) {
                                Image(systemName: "play.fill")
                                Text("继续观看 · \(detail.episodes[min(p.episodeIndex, detail.episodes.count - 1)].name)")
                                Spacer()
                                Text("\(Int(p.fraction * 100))%").font(.caption)
                            }
                            .padding(.horizontal, 12)
                            .frame(maxWidth: .infinity, minHeight: 42)
                        }
                        .buttonStyle(.borderedProminent)
                        .padding(.horizontal)
                    }

                    meta(detail)

                    if !detail.content.isEmpty {
                        Text(detail.content)
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                            .lineLimit(8)
                            .padding(.horizontal)
                    }

                    if detail.episodes.isEmpty {
                        Text("这个源没有给出可直接播放的地址（可能是需要解析的网页链接）。本客户端只播 m3u8 / mp4 直链。")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                            .padding(.horizontal)
                    } else {
                        HStack {
                            Text("选集（\(detail.episodes.count)）").font(.headline)
                            Spacer()
                            if store.progress(for: item) != nil {
                                Button("清除进度") { store.clearProgress(for: item) }
                                    .font(.caption)
                            }
                        }
                        .padding(.horizontal)

                        LazyVGrid(columns: columns, spacing: 8) {
                            ForEach(detail.episodes) { ep in
                                Button {
                                    store.recordHistory(site: site, item: item)
                                    target = PlayTarget(id: ep.index)
                                } label: {
                                    VStack(spacing: 2) {
                                        Text(ep.name)
                                            .font(.caption)
                                            .lineLimit(1)
                                        if let p = store.progress(for: item), p.episodeIndex == ep.index {
                                            ProgressView(value: p.fraction)
                                                .progressViewStyle(.linear)
                                                .tint(.green)
                                                .frame(height: 2)
                                        }
                                    }
                                    .frame(maxWidth: .infinity, minHeight: 36)
                                    .padding(.horizontal, 4)
                                    .background(Color.gray.opacity(0.14))
                                    .clipShape(RoundedRectangle(cornerRadius: 8))
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .padding(.horizontal)
                    }
                }
            }
            .padding(.vertical)
        }
        .navigationTitle(item.name)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    store.toggleFavorite(site: site, item: item)
                } label: {
                    Image(systemName: store.isFavorite(item) ? "heart.fill" : "heart")
                }
            }
        }
        .fullScreenCover(item: $target) { t in
            if let detail, t.id < detail.episodes.count {
                PlayerView(site: site, item: item, episodes: detail.episodes, startIndex: t.id)
                    .environmentObject(store)
            }
        }
        .task { if detail == nil { await load() } }
    }

    private var header: some View {
        HStack(alignment: .top, spacing: 14) {
            AsyncImage(url: URL(string: detail?.pic.isEmpty == false ? detail!.pic : item.pic)) { phase in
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
            .frame(width: 104, height: 146)
            .clipShape(RoundedRectangle(cornerRadius: 8))

            VStack(alignment: .leading, spacing: 6) {
                Text(item.name).font(.title3.bold())
                if !item.remarks.isEmpty {
                    Text(item.remarks).font(.caption).foregroundStyle(.secondary)
                }
                Text(site.name).font(.caption).foregroundStyle(.secondary)
                if let detail {
                    let bits = [detail.year, detail.area].filter { !$0.isEmpty }
                    if !bits.isEmpty {
                        Text(bits.joined(separator: " · ")).font(.caption2).foregroundStyle(.secondary)
                    }
                }
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal)
    }

    private func meta(_ detail: VideoDetail) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            if !detail.playFrom.isEmpty {
                Label(detail.playFrom.replacingOccurrences(of: "$$$", with: " / "),
                      systemImage: "dot.radiowaves.left.and.right")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
            }
            if !detail.director.isEmpty {
                Text("导演：\(detail.director)").font(.caption2).foregroundStyle(.secondary).lineLimit(2)
            }
            if !detail.actor.isEmpty {
                Text("主演：\(detail.actor)").font(.caption2).foregroundStyle(.secondary).lineLimit(2)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal)
    }

    private func load() async {
        loading = true
        do {
            detail = try await APIClient.shared.detail(of: site, vodID: item.vodID)
            error = nil
            store.recordHistory(site: site, item: item)
        } catch {
            self.error = error.localizedDescription
        }
        loading = false
    }
}
