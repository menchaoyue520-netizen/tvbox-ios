import Foundation

enum APIError: LocalizedError {
    case badURL
    case http(Int)
    case parse(String)

    var errorDescription: String? {
        switch self {
        case .badURL: return "接口地址无效"
        case .http(let code): return "请求失败 HTTP \(code)"
        case .parse(let msg): return "数据解析失败：\(msg)"
        }
    }
}

final class APIClient {
    static let shared = APIClient()

    private let session: URLSession

    private init() {
        let cfg = URLSessionConfiguration.default
        cfg.timeoutIntervalForRequest = 15
        cfg.timeoutIntervalForResource = 30
        cfg.requestCachePolicy = .reloadIgnoringLocalCacheData
        session = URLSession(configuration: cfg)
    }

    // MARK: - 工具

    private var queryAllowed: CharacterSet {
        var set = CharacterSet.urlQueryAllowed
        set.removeCharacters(in: "&=+?#%")
        return set
    }

    /// 把 ac=xxx 之类的参数拼到 api 上
    func makeURL(api: String, params: [String: String] = [:]) -> URL? {
        var base = api.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !base.isEmpty else { return nil }
        if !params.isEmpty {
            let sep = base.contains("?") ? "&" : "?"
            let parts = params.map { key, value -> String in
                let k = key.addingPercentEncoding(withAllowedCharacters: queryAllowed) ?? key
                let v = value.addingPercentEncoding(withAllowedCharacters: queryAllowed) ?? value
                return "\(k)=\(v)"
            }
            base += sep + parts.joined(separator: "&")
        }
        return URL(string: base)
    }

    private func request(_ url: URL) -> URLRequest {
        var req = URLRequest(url: url)
        req.setValue(
            "Mozilla/5.0 (iPhone; CPU iPhone OS 17_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.0 Mobile/15E148 Safari/604.1",
            forHTTPHeaderField: "User-Agent"
        )
        return req
    }

    private func fetchJSON(_ url: URL) async throws -> [String: Any] {
        let (data, resp) = try await session.data(for: request(url))
        if let http = resp as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
            throw APIError.http(http.statusCode)
        }
        guard let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw APIError.parse("返回的不是 JSON 对象")
        }
        return obj
    }

    // MARK: - 配置

    func loadConfig(from urlString: String) async throws -> [Site] {
        let text = urlString.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let url = URL(string: text) else { throw APIError.badURL }
        let (data, resp) = try await session.data(for: request(url))
        if let http = resp as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
            throw APIError.http(http.statusCode)
        }
        return try parseConfig(data: data)
    }

    func parseConfig(data: Data) throws -> [Site] {
        if let cfg = try? JSONDecoder().decode(ConfigFile.self, from: data), !cfg.sites.isEmpty {
            return cfg.sites
        }
        guard let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let arr = obj["sites"] as? [[String: Any]] else {
            throw APIError.parse("找不到 sites 字段")
        }
        var sites: [Site] = []
        for raw in arr {
            let api = str(raw["api"])
            guard !api.isEmpty else { continue }
            let key = str(raw["key"])
            let name = str(raw["name"])
            sites.append(
                Site(
                    key: key.isEmpty ? api : key,
                    name: name.isEmpty ? key : name,
                    api: api,
                    type: int(raw["type"])
                )
            )
        }
        guard !sites.isEmpty else { throw APIError.parse("配置里没有可用站点") }
        return sites
    }

    // MARK: - 分类

    func categories(of site: Site) async throws -> [Category] {
        guard let url = makeURL(api: site.api, params: ["ac": "list"]) else { throw APIError.badURL }
        let obj = try await fetchJSON(url)
        guard let arr = obj["class"] as? [[String: Any]] else { return [] }
        return arr.compactMap { raw in
            let id = str(raw["type_id"])
            let name = str(raw["type_name"])
            guard !id.isEmpty, !name.isEmpty else { return nil }
            return Category(id: id, name: name)
        }
    }

    // MARK: - 列表 / 搜索

    func videos(of site: Site, categoryID: String, page: Int) async throws -> [VideoItem] {
        var params: [String: String] = ["ac": "detail", "pg": "\(page)"]
        if !categoryID.isEmpty { params["t"] = categoryID }
        guard let url = makeURL(api: site.api, params: params) else { throw APIError.badURL }
        let obj = try await fetchJSON(url)
        return parseVideos(obj, site: site)
    }

    func search(_ keyword: String, in site: Site, page: Int) async throws -> [VideoItem] {
        guard let url = makeURL(api: site.api, params: ["ac": "detail", "wd": keyword, "pg": "\(page)"]) else {
            throw APIError.badURL
        }
        let obj = try await fetchJSON(url)
        return parseVideos(obj, site: site)
    }

    private func parseVideos(_ obj: [String: Any], site: Site) -> [VideoItem] {
        guard let arr = obj["list"] as? [[String: Any]] else { return [] }
        return arr.compactMap { raw in
            let vodID = str(raw["vod_id"])
            let name = str(raw["vod_name"])
            guard !vodID.isEmpty, !name.isEmpty else { return nil }
            return VideoItem(
                siteKey: site.key,
                vodID: vodID,
                name: name,
                pic: str(raw["vod_pic"]),
                remarks: str(raw["vod_remarks"])
            )
        }
    }

    // MARK: - 详情

    func detail(of site: Site, vodID: String) async throws -> VideoDetail {
        guard let url = makeURL(api: site.api, params: ["ac": "detail", "ids": vodID]) else {
            throw APIError.badURL
        }
        let obj = try await fetchJSON(url)
        guard let arr = obj["list"] as? [[String: Any]], let first = arr.first else {
            throw APIError.parse("详情为空")
        }
        let playFrom = str(first["vod_play_from"])
        let playURL = str(first["vod_play_url"])
        return VideoDetail(
            vodID: vodID,
            name: str(first["vod_name"]),
            pic: str(first["vod_pic"]),
            content: cleanHTML(str(first["vod_content"])),
            episodes: parseEpisodes(playURL, preferred: playFrom),
            playFrom: playFrom
        )
    }

    private func parseEpisodes(_ raw: String, preferred: String) -> [Episode] {
        guard !raw.isEmpty else { return [] }
        let groups = raw.components(separatedBy: "$$$")
        let froms = preferred.components(separatedBy: "$$$").map {
            $0.trimmingCharacters(in: .whitespaces)
        }
        var picked = groups.first ?? ""
        if let idx = froms.firstIndex(where: { $0.lowercased().contains("m3u8") }), idx < groups.count {
            picked = groups[idx]
        }

        var episodes: [Episode] = []
        for (i, chunk) in picked.components(separatedBy: "#").enumerated() {
            let parts = chunk.components(separatedBy: "$")
            guard parts.count >= 2 else { continue }
            let name = parts[0].trimmingCharacters(in: .whitespaces)
            let link = parts[1...].joined(separator: "$").trimmingCharacters(in: .whitespaces)
            guard link.lowercased().hasPrefix("http") else { continue }
            episodes.append(
                Episode(index: i, name: name.isEmpty ? "第\(i + 1)集" : name, url: link)
            )
        }
        return episodes
    }

    private func cleanHTML(_ text: String) -> String {
        var s = text
        s = s.replacingOccurrences(of: "<br />", with: "\n")
        s = s.replacingOccurrences(of: "<br/>", with: "\n")
        s = s.replacingOccurrences(of: "<br>", with: "\n")
        s = s.replacingOccurrences(of: "&nbsp;", with: " ")
        if let regex = try? NSRegularExpression(pattern: "<[^>]+>", options: []) {
            let range = NSRange(location: 0, length: s.utf16.count)
            s = regex.stringByReplacingMatches(in: s, options: [], range: range, withTemplate: "")
        }
        return s.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    // MARK: - 类型转换

    private func str(_ any: Any?) -> String {
        switch any {
        case let v as String: return v
        case let v as NSNumber: return v.stringValue
        case let v as Int: return "\(v)"
        case let v as Double: return v.truncatingRemainder(dividingBy: 1) == 0 ? "\(Int(v))" : "\(v)"
        default: return ""
        }
    }

    private func int(_ any: Any?) -> Int {
        switch any {
        case let v as Int: return v
        case let v as NSNumber: return v.intValue
        case let v as String: return Int(v) ?? 0
        default: return 0
        }
    }
}
