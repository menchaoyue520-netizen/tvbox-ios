import SwiftUI
import AVKit

struct DetailView: View {
    let site: Site
    let item: VideoItem

    @EnvironmentObject var store: AppStore
    @State private var detail: VideoDetail?
    @State private var loading = true
    @State private var error: String?
    @State private var playing: Episode?

    private let columns = [GridItem(.adaptive(minimum: 88), spacing: 10)]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                header

                if loading {
                    HStack(spacing: 10) { ProgressView(); Text("加载详情…").foregroundStyle(.secondary) }
                        .padding(.horizontal)
                } else if let error {
                    Text(error).font(.footnote).foregroundStyle(.secondary).padding(.horizontal)
                } else if let detail {
                    if !detail.content.isEmpty {
                        Text(detail.content)
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                            .padding(.horizontal)
                    }

                    if detail.episodes.isEmpty {
                        Text("这个源没有给出可直接播放的地址（可能是需要解析的页面链接），本客户端只支持直连 m3u8 / mp4。")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                            .padding(.horizontal)
                    } else {
                        Text("选集（\(detail.episodes.count)）")
                            .font(.headline)
                            .padding(.horizontal)

                        LazyVGrid(columns: columns, spacing: 10) {
                            ForEach(detail.episodes) { ep in
                                Button {
                                    playing = ep
                                    store.recordHistory(site: site, item: item)
                                } label: {
                                    Text(ep.name)
                                        .font(.footnote)
                                        .lineLimit(1)
                                        .frame(maxWidth: .infinity, minHeight: 38)
                                        .padding(.horizontal, 6)
                                        .background(Color.secondary.opacity(0.14))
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
        .sheet(item: $playing) { ep in
            PlayerView(title: item.name, episode: ep)
        }
        .task { await load() }
    }

    private var header: some View {
        HStack(alignment: .top, spacing: 14) {
            AsyncImage(url: URL(string: detail?.pic.isEmpty == false ? detail!.pic : item.pic)) { phase in
                switch phase {
                case .success(let image):
                    image.resizable().scaledToFill()
                default:
                    ZStack {
                        Color.secondary.opacity(0.12)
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
                if let detail, !detail.playFrom.isEmpty {
                    Text(detail.playFrom.replacingOccurrences(of: "$$$", with: " / "))
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                }
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal)
    }

    private func load() async {
        do {
            detail = try await APIClient.shared.detail(of: site, vodID: item.vodID)
        } catch {
            self.error = error.localizedDescription
        }
        loading = false
    }
}

// MARK: - 播放器

struct PlayerView: View {
    let title: String
    let episode: Episode

    @Environment(\.dismiss) private var dismiss
    @State private var player: AVPlayer?

    var body: some View {
        NavigationStack {
            ZStack {
                Color.black.ignoresSafeArea()
                if let player {
                    VideoPlayer(player: player)
                        .ignoresSafeArea(edges: .bottom)
                } else {
                    ProgressView().tint(.white)
                }
            }
            .navigationTitle("\(title) · \(episode.name)")
            .navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(.visible, for: .navigationBar)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("关闭") { dismiss() }
                }
            }
        }
        .onAppear {
            guard let url = URL(string: episode.url) else { return }
            let p = AVPlayer(url: url)
            player = p
            p.play()
        }
        .onDisappear {
            player?.pause()
            player = nil
        }
    }
}
