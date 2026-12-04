import Foundation

/// 源配置里的一个站点（兼容 TVBox 配置的 sites 项）
struct Site: Codable, Identifiable, Hashable {
    var key: String
    var name: String
    var api: String
    /// 1 / 3 = 苹果CMS JSON 接口；0 = XML 接口（本客户端不支持）
    var type: Int
    /// 所属仓库名，用于分组展示
    var group: String
    /// 是否参与聚合搜索
    var enabled: Bool

    var id: String { key }
    var supported: Bool { type == 1 || type == 3 }

    init(key: String, name: String, api: String, type: Int, group: String = "", enabled: Bool = true) {
        self.key = key
        self.name = name
        self.api = api
        self.type = type
        self.group = group
        self.enabled = enabled
    }

    private enum CodingKeys: String, CodingKey {
        case key, name, api, type, group, enabled
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        key = (try? c.decode(String.self, forKey: .key)) ?? ""
        name = (try? c.decode(String.self, forKey: .name)) ?? ""
        api = (try? c.decode(String.self, forKey: .api)) ?? ""
        type = (try? c.decode(Int.self, forKey: .type)) ?? 1
        group = (try? c.decode(String.self, forKey: .group)) ?? ""
        enabled = (try? c.decode(Bool.self, forKey: .enabled)) ?? true
        if key.isEmpty { key = api }
        if name.isEmpty { name = key }
    }
}

/// 一个仓库（多仓配置里的 urls 项）
struct Repo: Codable, Identifiable, Hashable {
    var name: String
    var url: String

    var id: String { "\(name)|\(url)" }
}

/// 直播源（TVBox 配置里的 lives 项）
struct LiveSource: Codable, Identifiable, Hashable {
    var name: String
    var url: String
    var group: String
    /// 0 = m3u / txt 频道列表
    var type: Int

    var id: String { "\(name)|\(url)" }

    init(name: String, url: String, group: String = "直播", type: Int = 0) {
        self.name = name
        self.url = url
        self.group = group
        self.type = type
    }

    private enum CodingKeys: String, CodingKey { case name, url, group, type }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        name = (try? c.decode(String.self, forKey: .name)) ?? ""
        url = (try? c.decode(String.self, forKey: .url)) ?? ""
        group = (try? c.decode(String.self, forKey: .group)) ?? "直播"
        type = (try? c.decode(Int.self, forKey: .type)) ?? 0
        if name.isEmpty { name = "直播" }
    }
}

/// 解析后的直播频道
struct LiveChannel: Identifiable, Hashable {
    var name: String
    var url: String
    var group: String
    var logo: String
    var sourceName: String

    var id: String { "\(sourceName)|\(group)|\(name)|\(url)" }

    init(name: String, url: String, group: String, logo: String = "", sourceName: String = "") {
        self.name = name
        self.url = url
        self.group = group
        self.logo = logo
        self.sourceName = sourceName
    }
}

/// TVBox 风格的配置文件：sites / lives / urls 三种字段都可能出现
struct ConfigFile: Codable {
    var sites: [Site]?
    var lives: [LiveSource]?
    var urls: [Repo]?
}

/// 列表里的影片条目
struct VideoItem: Codable, Identifiable, Hashable {
    var siteKey: String
    var siteName: String
    var vodID: String
    var name: String
    var pic: String
    var remarks: String
    var year: String
    var area: String
    var kind: String
    var score: String

    var id: String { "\(siteKey)|\(vodID)" }

    init(siteKey: String, siteName: String = "", vodID: String, name: String, pic: String,
         remarks: String = "", year: String = "", area: String = "", kind: String = "", score: String = "") {
        self.siteKey = siteKey
        self.siteName = siteName
        self.vodID = vodID
        self.name = name
        self.pic = pic
        self.remarks = remarks
        self.year = year
        self.area = area
        self.kind = kind
        self.score = score
    }

    private enum CodingKeys: String, CodingKey {
        case siteKey, siteName, vodID, name, pic, remarks, year, area, kind, score
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        siteKey = (try? c.decode(String.self, forKey: .siteKey)) ?? ""
        siteName = (try? c.decode(String.self, forKey: .siteName)) ?? ""
        vodID = (try? c.decode(String.self, forKey: .vodID)) ?? ""
        name = (try? c.decode(String.self, forKey: .name)) ?? ""
        pic = (try? c.decode(String.self, forKey: .pic)) ?? ""
        remarks = (try? c.decode(String.self, forKey: .remarks)) ?? ""
        year = (try? c.decode(String.self, forKey: .year)) ?? ""
        area = (try? c.decode(String.self, forKey: .area)) ?? ""
        kind = (try? c.decode(String.self, forKey: .kind)) ?? ""
        score = (try? c.decode(String.self, forKey: .score)) ?? ""
    }
}

struct Category: Identifiable, Hashable {
    var id: String
    var name: String
}

struct Episode: Identifiable, Hashable {
    var index: Int
    var name: String
    var url: String

    var id: String { "\(index)|\(url)" }
}

struct VideoDetail {
    var vodID: String
    var name: String
    var pic: String
    var content: String
    var episodes: [Episode]
    var playFrom: String
    var actor: String
    var director: String
    var year: String
    var area: String
}

/// 播放进度（断点续播）
struct PlayProgress: Codable, Hashable {
    var episodeIndex: Int
    var time: Double
    var duration: Double
    var updatedAt: Date

    var fraction: Double {
        guard duration > 0 else { return 0 }
        return min(max(time / duration, 0), 1)
    }
}

/// 收藏 / 历史里保存站点快照，避免换配置后打不开
struct SavedItem: Codable, Identifiable, Hashable {
    var site: Site
    var item: VideoItem
    var savedAt: Date

    var id: String { "\(site.key)|\(item.vodID)" }
}
