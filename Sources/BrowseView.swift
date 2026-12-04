import SwiftUI

// MARK: - 分类

struct CategoryView: View {
    let site: Site

    @State private var categories: [Category] = []
    @State private var loading = true
    @State private var error: String?
    @State private var query = ""
    @State private var showSearch = false

    private let columns = [GridItem(.adaptive(minimum: 104), spacing: 10)]

    var body: some View {
        ScrollView {
            if loading {
                HStack(spacing: 10) {
                    ProgressView()
                    Text("正在获取分类…").foregroundStyle(.secondary)
                }
                .padding(.top, 40)
            } else if let error {
                VStack(spacing: 10) {
                    Image(systemName: "wifi.exclamationmark").font(.largeTitle).foregroundStyle(.secondary)
                    Text(error).font(.footnote).foregroundStyle(.secondary)
                    Button("重试") { Task { await loadCategories() } }
                        .buttonStyle(.bordered)
                }
                .padding(.top, 60)
            } else if categories.isEmpty {
                Text("该站点没有返回分类，用右上角搜索直接找片。")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .padding(.top, 60)
            } else {
                LazyVGrid(columns: columns, spacing: 10) {
                    ForEach(categories) { category in
                        NavigationLink {
                            VideoListView(site: site, category: category)
                        } label: {
                            Text(category.name)
                                .font(.subheadline)
                                .lineLimit(1)
                                .frame(maxWidth: .infinity, minHeight: 44)
                                .background(Color.gray.opacity(0.14))
                                .clipShape(RoundedRectangle(cornerRadius: 10))
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding()
            }
        }
        .navigationTitle(site.name)
        .navigationBarTitleDisplayMode(.inline)
        .searchable(text: $query, prompt: "在本站点搜索")
        .onSubmit(of: .search) {
            if !query.trimmingCharacters(in: .whitespaces).isEmpty { showSearch = true }
        }
        .navigationDestination(isPresented: $showSearch) {
            AggregateSearchView(keyword: query.trimmingCharacters(in: .whitespaces), sites: [site])
        }
        .task { if categories.isEmpty { await loadCategories() } }
    }

    private func loadCategories() async {
        loading = true
        do {
            categories = try await APIClient.shared.categories(of: site)
            error = nil
        } catch {
            self.error = error.localizedDescription
        }
        loading = false
    }
}

// MARK: - 影片网格

struct VideoListView: View {
    let site: Site
    let category: Category

    @State private var items: [VideoItem] = []
    @State private var page = 1
    @State private var loading = false
    @State private var hasMore = true
    @State private var error: String?

    private let columns = [GridItem(.adaptive(minimum: 104), spacing: 10)]

    var body: some View {
        ScrollView {
            LazyVGrid(columns: columns, spacing: 14) {
                ForEach(items) { item in
                    NavigationLink {
                        DetailView(site: site, item: item)
                    } label: {
                        PosterCell(item: item)
                    }
                    .buttonStyle(.plain)
                    .onAppear {
                        if item.id == items.last?.id { Task { await loadNext() } }
                    }
                }
            }
            .padding(.horizontal, 12)
            .padding(.top, 8)

            if loading {
                ProgressView().padding(.vertical, 16)
            }

            if let error {
                Text(error).font(.footnote).foregroundStyle(.secondary).padding()
            }
        }
        .navigationTitle(category.name)
        .navigationBarTitleDisplayMode(.inline)
        .refreshable { await reload() }
        .task { if items.isEmpty { await loadNext() } }
    }

    private func reload() async {
        page = 1
        items = []
        hasMore = true
        error = nil
        await loadNext()
    }

    private func loadNext() async {
        guard !loading, hasMore else { return }
        loading = true
        do {
            let result = try await APIClient.shared.videos(of: site, categoryID: category.id, page: page)
            if result.isEmpty {
                hasMore = false
            } else {
                items.append(contentsOf: result)
                page += 1
            }
            error = nil
        } catch {
            self.error = error.localizedDescription
            hasMore = false
        }
        loading = false
    }
}

// MARK: - 搜索首页

struct SearchHomeView: View {
    @EnvironmentObject var store: AppStore
    @State private var query = ""
    @State private var go = false

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                TextField("片名、演员、类型", text: $query)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .submitLabel(.search)
                    .onSubmit(search)
                if !query.isEmpty {
                    Button {
                        query = ""
                    } label: {
                        Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary)
                    }
                }
            }
            .padding(10)
            .background(Color.gray.opacity(0.14))
            .clipShape(RoundedRectangle(cornerRadius: 10))

            Button {
                search()
            } label: {
                Label("聚合搜索 \(store.enabledSites().count) 个站点", systemImage: "sparkle.magnifyingglass")
                    .frame(maxWidth: .infinity, minHeight: 44)
            }
            .buttonStyle(.borderedProminent)
            .disabled(query.trimmingCharacters(in: .whitespaces).isEmpty)

            if !store.searchHistory.isEmpty {
                HStack {
                    Text("搜索历史").font(.subheadline).foregroundStyle(.secondary)
                    Spacer()
                    Button("清除") { store.clearSearchHistory() }
                        .font(.caption)
                }
                FlowChips(items: store.searchHistory) { keyword in
                    query = keyword
                    search()
                }
            }

            if store.enabledSites().isEmpty {
                Text("先去「站点」添加配置并启用至少一个站点，聚合搜索才有内容。")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }

            Spacer()
        }
        .padding()
        .navigationTitle("搜索")
        .navigationDestination(isPresented: $go) {
            AggregateSearchView(keyword: query.trimmingCharacters(in: .whitespaces), sites: nil)
        }
    }

    private func search() {
        let k = query.trimmingCharacters(in: .whitespaces)
        guard !k.isEmpty else { return }
        store.rememberSearch(k)
        go = true
    }
}

/// 简单的自动换行标签
struct FlowChips: View {
    let items: [String]
    let onTap: (String) -> Void

    private let columns = [GridItem(.adaptive(minimum: 78), spacing: 8)]

    var body: some View {
        LazyVGrid(columns: columns, alignment: .leading, spacing: 8) {
            ForEach(items, id: \.self) { text in
                Button {
                    onTap(text)
                } label: {
                    Text(text)
                        .font(.caption)
                        .lineLimit(1)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .background(Color.gray.opacity(0.14))
                        .clipShape(Capsule())
                }
                .buttonStyle(.plain)
            }
        }
    }
}

// MARK: - 聚合搜索

struct SearchGroup: Identifiable {
    var site: Site
    var items: [VideoItem]

    var id: String { site.key }
}

struct AggregateSearchView: View {
    let keyword: String
    /// nil 表示搜索全部已启用站点
    let sites: [Site]?

    @EnvironmentObject var store: AppStore
    @State private var results: [SearchGroup] = []
    @State private var loadingCount = 0
    @State private var finished = false

    private let columns = [GridItem(.adaptive(minimum: 104), spacing: 10)]

    var body: some View {
        ScrollView {
            if loadingCount > 0 {
                HStack(spacing: 10) {
                    ProgressView()
                    Text("正在搜索 \(loadingCount) 个站点…").font(.footnote).foregroundStyle(.secondary)
                }
                .padding(.top, 12)
            }

            ForEach(results) { group in
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Text(group.site.name).font(.headline)
                        Text("\(group.items.count)").font(.caption).foregroundStyle(.secondary)
                        Spacer()
                    }
                    .padding(.horizontal, 12)
                    .padding(.top, 12)

                    LazyVGrid(columns: columns, spacing: 14) {
                        ForEach(group.items) { item in
                            NavigationLink {
                                DetailView(site: group.site, item: item)
                            } label: {
                                PosterCell(item: item)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.horizontal, 12)
                }
            }

            if finished && results.isEmpty {
                VStack(spacing: 8) {
                    Image(systemName: "magnifyingglass").font(.largeTitle).foregroundStyle(.secondary)
                    Text("没有找到「\(keyword)」").foregroundStyle(.secondary)
                    Text("试试点开某个站点单独搜索，或检查站点是否被停用。")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
                .padding(.top, 60)
            }
        }
        .navigationTitle("搜索：\(keyword)")
        .navigationBarTitleDisplayMode(.inline)
        .task { if results.isEmpty { await run() } }
    }

    private func run() async {
        let targets: [Site]
        if let sites {
            targets = sites
        } else {
            targets = store.enabledSites().filter { !store.isDead($0) }
        }
        guard !targets.isEmpty else {
            finished = true
            return
        }
        loadingCount = targets.count
        finished = false
        results = []

        await withTaskGroup(of: (Site, [VideoItem], Bool).self) { group in
            for site in targets {
                group.addTask {
                    do {
                        let list = try await APIClient.shared.search(keyword, in: site, page: 1)
                        return (site, list, true)
                    } catch {
                        return (site, [], false)
                    }
                }
            }
            for await (site, list, ok) in group {
                loadingCount -= 1
                if ok {
                    store.markAlive(site)
                    if !list.isEmpty {
                        results.append(SearchGroup(site: site, items: list))
                        results.sort { $0.items.count > $1.items.count }
                    }
                } else {
                    store.markDead(site)
                }
            }
        }
        finished = true
    }
}

// MARK: - 海报单元

struct PosterCell: View {
    let item: VideoItem
    @EnvironmentObject private var store: AppStore

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            ZStack(alignment: .bottomTrailing) {
                AsyncImage(url: URL(string: item.pic)) { phase in
                    switch phase {
                    case .success(let image):
                        image.resizable().scaledToFill()
                    case .failure:
                        placeholder
                    default:
                        placeholder.overlay(ProgressView())
                    }
                }
                .frame(height: 150)
                .frame(maxWidth: .infinity)
                .clipped()
                .clipShape(RoundedRectangle(cornerRadius: 8))

                if let p = store.progress(for: item), p.fraction > 0.02 {
                    ProgressView(value: p.fraction)
                        .progressViewStyle(.linear)
                        .tint(.green)
                        .background(.black.opacity(0.4))
                        .frame(height: 3)
                        .padding(.horizontal, 4)
                }

                if !item.score.isEmpty, item.score != "0.0" {
                    Text(item.score)
                        .font(.caption2.bold())
                        .foregroundStyle(.yellow)
                        .padding(.horizontal, 4)
                        .padding(.vertical, 2)
                        .background(.black.opacity(0.55))
                        .clipShape(RoundedRectangle(cornerRadius: 4))
                        .padding(4)
                }
            }

            Text(item.name)
                .font(.footnote)
                .lineLimit(1)
            Text(item.remarks.isEmpty ? (item.year.isEmpty ? " " : item.year) : item.remarks)
                .font(.caption2)
                .foregroundStyle(.secondary)
                .lineLimit(1)
        }
    }

    private var placeholder: some View {
        ZStack {
            Color.gray.opacity(0.15)
            Image(systemName: "photo").foregroundStyle(.secondary)
        }
    }
}
