import Foundation
import SwiftUI

@MainActor
final class AppStore: ObservableObject {
    @Published var sites: [Site] = []
    @Published var selectedKey: String?
    @Published var favorites: [SavedItem] = []
    @Published var history: [SavedItem] = []
    @Published var configSource: String = ""
    @Published var lastError: String?

    private struct Persisted: Codable {
        var sites: [Site]
        var selectedKey: String?
        var favorites: [SavedItem]
        var history: [SavedItem]
        var configSource: String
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
        selectedKey = state.selectedKey
        favorites = state.favorites
        history = state.history
        configSource = state.configSource
    }

    private func save() {
        let state = Persisted(
            sites: sites,
            selectedKey: selectedKey,
            favorites: favorites,
            history: history,
            configSource: configSource
        )
        if let data = try? JSONEncoder().encode(state) {
            try? data.write(to: fileURL, options: .atomic)
        }
    }

    // MARK: - 源配置

    func addConfig(fromURL text: String) async {
        do {
            let newSites = try await APIClient.shared.loadConfig(from: text)
            merge(newSites, source: text)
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
            let newSites = try APIClient.shared.parseConfig(data: data)
            merge(newSites, source: "本地导入")
            lastError = nil
        } catch {
            lastError = error.localizedDescription
        }
    }

    private func merge(_ newSites: [Site], source: String) {
        for site in newSites {
            if let idx = sites.firstIndex(where: { $0.key == site.key }) {
                sites[idx] = site
            } else {
                sites.append(site)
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
        selectedKey = nil
        configSource = ""
        save()
    }

    func select(_ site: Site) {
        selectedKey = site.key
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

    func clearHistory() {
        history = []
        save()
    }

    func clearFavorites() {
        favorites = []
        save()
    }
}
