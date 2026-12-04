import Foundation

/// 源配置里的一个站点
struct Site: Codable, Identifiable, Hashable {
    var key: String
    var name: String
    var api: String
    /// 1 / 3 = 苹果CMS JSON 接口；0 = XML 接口（本客户端不支持）
    var type: Int

    var id: String { key }
    var supported: Bool { type == 1 || type == 3 }
}

/// TVBox 风格的配置文件：{"sites":[{key,name,type,api}]}
struct ConfigFile: Codable {
    var sites: [Site]
}

/// 列表里的影片条目
struct VideoItem: Codable, Identifiable, Hashable {
    var siteKey: String
    var vodID: String
    var name: String
    var pic: String
    var remarks: String

    var id: String { "\(siteKey)|\(vodID)" }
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
}

/// 收藏 / 历史里保存站点快照，避免换配置后打不开
struct SavedItem: Codable, Identifiable, Hashable {
    var site: Site
    var item: VideoItem
    var savedAt: Date

    var id: String { "\(site.key)|\(item.vodID)" }
}
