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

/// 解析出来的配置内容
struct ParsedConfig {
    var sites: [Site] = []
    var lives: [LiveSource] = []
    var repos: [Repo] = []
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
        set.remove(charactersIn: "&=+?#%")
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

    private func fetchData(_ url: URL) async throws -> Data {
        let (data, resp) = try await session.data(for: request(url))
        if let http = resp as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
            throw APIError.http(http.statusCode)
        }
        return data
    }

    private func fetchJSON(_ url: URL) async throws -> [String: Any] {
        let data = try await fetchData(url)
        guard let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw APIError.parse("返回的不是 JSON 对象")
        }
        return obj
    }

    // MARK: - 配置（单仓 / 多仓）

    /// 拉取配置，遇到多仓（urls 字段）会自动展开一层子仓
    func resolveConfig(urlString: String, depth: Int = 0) async throws -> ParsedConfig {
        let text = urlString.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let url = URL(string: text) else { throw APIError.badURL }
        let data = try await fetchData(url)
        let parsed = try parseConfig(data: data)

        var result = parsed
        if !parsed.repos.isEmpty && depth < 2 {
            for repo in parsed.repos.prefix(12) {
                guard let repoURL = URL(string: repo.url) else { continue }
                guard let sub = try? await fetchData(repoURL) else { continue }
                guard let subConfig = try? parseConfig(data: sub, groupFallback: repo.name) else { continue }
                var fresh: [Site] = []
                for site in subConfig.sites {
                    if !result.sites.contains(where: { $0.key == site.key }),
                       !fresh.contains(where: { $0.key == site.key }) {
                        fresh.append(site)
                    }
                }
                result.sites.append(contentsOf: fresh)
                result.lives.append(contentsOf: subConfig.lives)
            }
        }
        if result.sites.isEmpty && result.lives.isEmpty {
            throw APIError.parse("配置里既没有可用站点，也没有直播源")
        }
        return result
    }

    func parseConfig(data: Data, groupFallback: String = "") throws -> ParsedConfig {
        guard let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw APIError.parse("配置不是合法 JSON")
        }
        var result = ParsedConfig()

        if let arr = obj["urls"] as? [[String: Any]] {
            for raw in arr {
                let url = str(raw["url"])
                guard !url.isEmpty else { continue }
                let name = str(raw["name"])
                result.repos.append(Repo(name: name.isEmpty ? "仓库\(result.repos.count + 1)" : name, url: url))
            }
        }

        if let arr = obj["sites"] as? [[String: Any]] {
            for raw in arr {
                let api = str(raw["api"])
                guard !api.isEmpty else { continue }
                let key = str(raw["key"])
                let name = str(raw["name"])
                let group = str(raw["group"])
                result.sites.append(
                    Site(
                        key: key.isEmpty ? api : key,
                        name: name.isEmpty ? key : name,
                        api: api,
                        type: int(raw["type"]),
                        group: group.isEmpty ? groupFallback : group
                    )
                )
            }
        }

        if let arr = obj["lives"] as? [[String: Any]] {
            for raw in arr {
                let url = str(raw["url"])
                guard !url.isEmpty else { continue }
                let name = str(raw["name"])
                let group = str(raw["group"])
                result.lives.append(
                    LiveSource(
                        name: name.isEmpty ? "直播" : name,
                        url: url,
                        group: group.isEmpty ? (name.isEmpty ? "直播" : name) : group,
                        type: int(raw["type"])
                    )
                )
            }
        }

        if !result.sites.isEmpty {
            // 补上站点分组的前缀，避免多个仓同名
            if !groupFallback.isEmpty {
                for i in result.sites.indices where result.sites[i].group.isEmpty {
                    result.sites[i].group = groupFallback
                }
            }
        }
        return result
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
                siteName: site.name,
                vodID: vodID,
                name: name,
                pic: normalizePic(str(raw["vod_pic"])),
                remarks: str(raw["vod_remarks"]),
                year: str(raw["vod_year"]),
                area: str(raw["vod_area"]),
                kind: str(raw["vod_class"]),
                score: str(raw["vod_score"])
            )
        }
    }

    private func normalizePic(_ pic: String) -> String {
        let p = pic.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !p.isEmpty else { return "" }
        if p.hasPrefix("//") { return "https:" + p }
        if p.hasPrefix("http") { return p }
        return p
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
            pic: normalizePic(str(first["vod_pic"])),
            content: cleanHTML(str(first["vod_content"])),
            episodes: parseEpisodes(playURL, preferred: playFrom),
            playFrom: playFrom,
            actor: str(first["vod_actor"]),
            director: str(first["vod_director"]),
            year: str(first["vod_year"]),
            area: str(first["vod_area"])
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

    // MARK: - 直播

    /// 拉取直播源（支持 m3u 与 TVBox 的 txt 格式）
    func loadLiveChannels(_ source: LiveSource) async throws -> [LiveChannel] {
        guard let url = URL(string: source.url) else { throw APIError.badURL }
        let data = try await fetchData(url)
        let text = String(data: data, encoding: .utf8)
            ?? String(data: data, encoding: .isoLatin1)
            ?? ""
        guard !text.isEmpty else { throw APIError.parse("直播源内容为空") }
        if text.contains("#EXTM3U") || text.contains("#EXTINF") {
            return parseM3U(text, sourceName: source.name)
        }
        return parseTXTLive(text, sourceName: source.name)
    }

    private func parseM3U(_ text: String, sourceName: String) -> [LiveChannel] {
        var channels: [LiveChannel] = []
        var pendingName = ""
        var pendingGroup = ""
        var pendingLogo = ""

        for rawLine in text.components(separatedBy: .newlines) {
            let line = rawLine.trimmingCharacters(in: .whitespaces)
            if line.isEmpty { continue }
            if line.hasPrefix("#EXTINF") {
                pendingName = attribute(line, key: "tvg-name")
                if pendingName.isEmpty {
                    if let comma = line.lastIndex(of: ",") {
                        pendingName = String(line[line.index(after: comma)...]).trimmingCharacters(in: .whitespaces)
                    }
                }
                pendingGroup = attribute(line, key: "group-title")
                pendingLogo = attribute(line, key: "tvg-logo")
            } else if line.hasPrefix("#") {
                continue
            } else if line.lowercased().hasPrefix("http") {
                let name = pendingName.isEmpty ? "频道\(channels.count + 1)" : pendingName
                channels.append(
                    LiveChannel(
                        name: name,
                        url: line,
                        group: pendingGroup.isEmpty ? "未分组" : pendingGroup,
                        logo: pendingLogo,
                        sourceName: sourceName
                    )
                )
                pendingName = ""
                pendingGroup = ""
                pendingLogo = ""
            }
        }
        return channels
    }

    private func attribute(_ line: String, key: String) -> String {
        guard let range = line.range(of: key + "=\"") else { return "" }
        let rest = line[range.upperBound...]
        guard let end = rest.firstIndex(of: "\"") else { return "" }
        return String(rest[..<end])
    }

    private func parseTXTLive(_ text: String, sourceName: String) -> [LiveChannel] {
        var channels: [LiveChannel] = []
        var currentGroup = "未分组"
        for rawLine in text.components(separatedBy: .newlines) {
            let line = rawLine.trimmingCharacters(in: .whitespaces)
            if line.isEmpty || line.hasPrefix("#") { continue }
            if line.contains("#genre#") {
                currentGroup = line.components(separatedBy: "#genre#").first?
                    .trimmingCharacters(in: .whitespaces) ?? currentGroup
                continue
            }
            let parts = line.components(separatedBy: ",")
            guard parts.count >= 2 else { continue }
            let name = parts[0].trimmingCharacters(in: .whitespaces)
            let link = parts[1...].joined(separator: ",").trimmingCharacters(in: .whitespaces)
            guard !name.isEmpty, link.lowercased().hasPrefix("http") else { continue }
            channels.append(
                LiveChannel(name: name, url: link, group: currentGroup, sourceName: sourceName)
            )
        }
        return channels
    }

    // MARK: - 类型转换

    private func str(_ any: Any?) -> String {
        guard let any else { return "" }
        if let v = any as? String { return v }
        if let v = any as? NSNumber { return v.stringValue }
        return "\(any)"
    }

    private func int(_ any: Any?) -> Int {
        guard let any else { return 0 }
        if let v = any as? NSNumber { return v.intValue }
        if let v = any as? String { return Int(v) ?? 0 }
        return 0
    }
}
