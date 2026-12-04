import Foundation
import SwiftUI

struct SiteGroup: Identifiable {
    var name: String
    var sites: [Site]

    var id: String { name }
}

@MainActor
final class AppStore: ObservableObject {
    @Published var sites: [Site] = []
    @Published var liveSources: [LiveSource] = []
    @Published var repos: [Repo] = []
    @Published var selectedKey: String?
    @Published var favorites: [SavedItem] = []
    @Published var history: [SavedItem] = []
    @Published var configSource: String = ""
    @Published var lastError: String?
    @Published var progress: [String: PlayProgress] = [:]
    @Published var searchHistory: [String] = []
    @Published var deadSites: [String: Date] = [:]

    /// 播放器偏好
    @Published var autoNextEpisode: Bool = true
    @Published var resumePlayback: Bool = true
    @Published var defaultSpeed: Double = 1.0

    private struct Persisted: Codable {
        var sites: [Site]
        var liveSources: [LiveSource]
        var repos: [Repo]
        var selectedKey: String?
        var favorites: [SavedItem]
        var history: [SavedItem]
        var configSource: String
        var progress: [String: PlayProgress]
        var searchHistory: [String]
        var deadSites: [String: Date]
        var autoNextEpisode: Bool
        var resumePlayback: Bool
        var defaultSpeed: Double

        private enum CodingKeys: String, CodingKey {
            case sites, liveSources, repos, selectedKey, favorites, history, configSource
            case progress, searchHistory, deadSites, autoNextEpisode, resumePlayback, defaultSpeed
        }

        init(sites: [Site], liveSources: [LiveSource], repos: [Repo], selectedKey: String?,
             favorites: [SavedItem], history: [SavedItem], configSource: String,
             progress: [String: PlayProgress], searchHistory: [String], deadSites: [String: Date],
             autoNextEpisode: Bool, resumePlayback: Bool, defaultSpeed: Double) {
            self.sites = sites
            self.liveSources = liveSources
            self.repos = repos
            self.selectedKey = selectedKey
            self.favorites = favorites
            self.history = history
            self.configSource = configSource
            self.progress = progress
            self.searchHistory = searchHistory
            self.deadSites = deadSites
            self.autoNextEpisode = autoNextEpisode
            self.resumePlayback = resumePlayback
            self.defaultSpeed = defaultSpeed
        }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            sites = (try? c.decode([Site].self, forKey: .sites)) ?? []
            liveSources = (try? c.decode([LiveSource].self, forKey: .liveSources)) ?? []
            repos = (try? c.decode([Repo].self, forKey: .repos)) ?? []
            selectedKey = try? c.decodeIfPresent(String.self, forKey: .selectedKey)
            favorites = (try? c.decode([SavedItem].self, forKey: .favorites)) ?? []
            history = (try? c.decode([SavedItem].self, forKey: .history)) ?? []
            configSource = (try? c.decode(String.self, forKey: .configSource)) ?? ""
            progress = (try? c.decode([String: PlayProgress].self, forKey: .progress)) ?? [:]
            searchHistory = (try? c.decode([String].self, forKey: .searchHistory)) ?? []
            deadSites = (try? c.decode([String: Date].self, forKey: .deadSites)) ?? [:]
            autoNextEpisode = (try? c.decode(Bool.self, forKey: .autoNextEpisode)) ?? true
            resumePlayback = (try? c.decode(Bool.self, forKey: .resumePlayback)) ?? true
            defaultSpeed = (try? c.decode(Double.self, forKey: .defaultSpeed)) ?? 1.0
        }
    }

    private var fileURL: URL {
        let dir = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        return dir.appendingPathComponent("tvbox_state.json")
    }

    init() {
        load()
    }

    // MARK: - 持久化

    private func load() {
        guard let data = try? Data(contentsOf: fileURL),
              let state = try? JSONDecoder().decode(Persisted.self, from: data) else {
            return
        }
        sites = state.sites
        liveSources = state.liveSources
        repos = state.repos
        selectedKey = state.selectedKey
        favorites = state.favorites
        history = state.history
        configSource = state.configSource
        progress = state.progress
        searchHistory = state.searchHistory
        deadSites = state.deadSites
        autoNextEpisode = state.autoNextEpisode
        resumePlayback = state.resumePlayback
        defaultSpeed = state.defaultSpeed
    }

    func save() {
        let state = Persisted(
            sites: sites,
            liveSources: liveSources,
            repos: repos,
            selectedKey: selectedKey,
            favorites: favorites,
            history: history,
            configSource: configSource,
            progress: progress,
            searchHistory: searchHistory,
            deadSites: deadSites,
            autoNextEpisode: autoNextEpisode,
            resumePlayback: resumePlayback,
            defaultSpeed: defaultSpeed
        )
        if let data = try? JSONEncoder().encode(state) {
            try? data.write(to: fileURL, options: .atomic)
        }
    }

    // MARK: - 源配置

    /// 从地址导入（支持单仓 sites、多仓 urls、以及 lives）
    func addConfig(fromURL text: String) async {
        do {
            let parsed = try await APIClient.shared.resolveConfig(urlString: text)
            merge(parsed, source: text)
            lastError = nil
        } catch {
            lastError = error.localizedDescription
        }
    }

    func addConfig(fromJSON text: String) {
        guard let data = text.data(using: .utf8) else {
            lastError = "文本编码失败"
            return
        }
        do {
            let parsed = try APIClient.shared.parseConfig(data: data)
            guard !parsed.sites.isEmpty || !parsed.lives.isEmpty || !parsed.repos.isEmpty else {
                lastError = "配置里没有 sites / lives / urls 字段"
                return
            }
            if !parsed.repos.isEmpty && parsed.sites.isEmpty && parsed.lives.isEmpty {
                // 多仓：让用户改用网络导入，这里提示一下
                lastError = "这是一份多仓配置，请把上方地址填成它的 URL 后拉取导入"
                return
            }
            merge(parsed, source: "本地导入")
            lastError = nil
        } catch {
            lastError = error.localizedDescription
        }
    }

    private func merge(_ parsed: ParsedConfig, source: String) {
        for site in parsed.sites {
            if let idx = sites.firstIndex(where: { $0.key == site.key }) {
                var merged = site
                merged.enabled = sites[idx].enabled
                sites[idx] = merged
            } else {
                sites.append(site)
            }
        }
        for live in parsed.lives {
            if !liveSources.contains(where: { $0.url == live.url && $0.name == live.name }) {
                liveSources.append(live)
            }
        }
        for repo in parsed.repos {
            if !repos.contains(where: { $0.url == repo.url }) {
                repos.append(repo)
            }
        }
        if selectedKey == nil || !sites.contains(where: { $0.key == selectedKey }) {
            selectedKey = sites.first(where: { $0.supported })?.key
        }
        configSource = source
        save()
    }

    func removeAllSites() {
        sites = []
        liveSources = []
        repos = []
        selectedKey = nil
        configSource = ""
        deadSites = [:]
        save()
    }

    func select(_ site: Site) {
        selectedKey = site.key
        save()
    }

    func toggleEnabled(_ site: Site) {
        guard let idx = sites.firstIndex(where: { $0.key == site.key }) else { return }
        sites[idx].enabled.toggle()
        save()
    }

    func removeSite(_ site: Site) {
        sites.removeAll { $0.key == site.key }
        deadSites[site.key] = nil
        if selectedKey == site.key { selectedKey = sites.first?.key }
        save()
    }

    func enabledSites() -> [Site] {
        sites.filter { $0.supported && $0.enabled }
    }

    /// 站点分组（各仓名 + 站点自带 group）
    func groupedSites() -> [SiteGroup] {
        var order: [String] = []
        var buckets: [String: [Site]] = [:]
        for site in sites {
            let key = site.group.isEmpty ? "默认" : site.group
            if buckets[key] == nil {
                order.append(key)
                buckets[key] = []
            }
            buckets[key]?.append(site)
        }
        return order.map { SiteGroup(name: $0, sites: buckets[$0] ?? []) }
    }

    // MARK: - 失效站点

    func markDead(_ site: Site) {
        deadSites[site.key] = Date()
        save()
    }

    func markAlive(_ site: Site) {
        deadSites[site.key] = nil
    }

    func isDead(_ site: Site) -> Bool {
        guard let when = deadSites[site.key] else { return false }
        return Date().timeIntervalSince(when) < 6 * 3600
    }

    // MARK: - 播放进度

    func progress(for item: VideoItem) -> PlayProgress? {
        progress[item.id]
    }

    func updateProgress(item: VideoItem, episodeIndex: Int, time: Double, duration: Double) {
        guard duration > 0 else { return }
        progress[item.id] = PlayProgress(
            episodeIndex: episodeIndex, time: time, duration: duration, updatedAt: Date()
        )
        save()
    }

    func clearProgress(for item: VideoItem) {
        progress[item.id] = nil
        save()
    }

    // MARK: - 搜索历史

    func rememberSearch(_ keyword: String) {
        let k = keyword.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !k.isEmpty else { return }
        searchHistory.removeAll { $0 == k }
        searchHistory.insert(k, at: 0)
        if searchHistory.count > 20 { searchHistory = Array(searchHistory.prefix(20)) }
        save()
    }

    func clearSearchHistory() {
        searchHistory = []
        save()
    }

    // MARK: - 收藏 / 历史

    func isFavorite(_ item: VideoItem) -> Bool {
        favorites.contains { $0.item.id == item.id }
    }

    func toggleFavorite(site: Site, item: VideoItem) {
        if let idx = favorites.firstIndex(where: { $0.item.id == item.id }) {
            favorites.remove(at: idx)
        } else {
            favorites.insert(SavedItem(site: site, item: item, savedAt: Date()), at: 0)
        }
        save()
    }

    func recordHistory(site: Site, item: VideoItem) {
        history.removeAll { $0.item.id == item.id }
        history.insert(SavedItem(site: site, item: item, savedAt: Date()), at: 0)
        if history.count > 100 {
            history = Array(history.prefix(100))
        }
        save()
    }

    func removeHistory(_ saved: SavedItem) {
        history.removeAll { $0.item.id == saved.item.id }
        save()
    }

    func clearHistory() {
        history = []
        save()
    }

    func clearFavorites() {
        favorites = []
        save()
    }
}
