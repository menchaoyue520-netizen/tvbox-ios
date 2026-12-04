import SwiftUI

// MARK: - 分类列表

struct CategoryView: View {
    let site: Site

    @State private var categories: [Category] = []
    @State private var loading = true
    @State private var error: String?
    @State private var query = ""
    @State private var showSearch = false

    var body: some View {
        List {
            if loading {
                Section {
                    HStack(spacing: 10) {
                        ProgressView()
                        Text("正在获取分类…").foregroundStyle(.secondary)
                    }
                }
            } else if let error {
                Section {
                    Text(error).foregroundStyle(.secondary)
                }
            } else if categories.isEmpty {
                Section {
                    Text("该站点没有返回分类，可用右上搜索直接找片。")
                        .foregroundStyle(.secondary)
                }
            } else {
                Section("分类") {
                    ForEach(categories) { category in
                        NavigationLink {
                            VideoListView(site: site, category: category)
                        } label: {
                            Text(category.name)
                        }
                    }
                }
            }
        }
        .navigationTitle(site.name)
        .navigationBarTitleDisplayMode(.inline)
        .searchable(text: $query, prompt: "搜索影片")
        .onSubmit(of: .search) {
            if !query.trimmingCharacters(in: .whitespaces).isEmpty { showSearch = true }
        }
        .navigationDestination(isPresented: $showSearch) {
            SearchView(site: site, keyword: query.trimmingCharacters(in: .whitespaces))
        }
        .task { await loadCategories() }
    }

    private func loadCategories() async {
        do {
            categories = try await APIClient.shared.categories(of: site)
        } catch {
            self.error = error.localizedDescription
        }
        loading = false
    }
}

// MARK: - 影片列表

struct VideoListView: View {
    let site: Site
    let category: Category

    @State private var items: [VideoItem] = []
    @State private var page = 1
    @State private var loading = false
    @State private var hasMore = true
    @State private var error: String?

    var body: some View {
        List {
            Section {
                ForEach(items) { item in
                    NavigationLink {
                        DetailView(site: site, item: item)
                    } label: {
                        VideoRow(item: item)
                    }
                }
            }

            if loading {
                Section {
                    HStack { Spacer(); ProgressView(); Spacer() }
                }
            }

            if let error {
                Section { Text(error).font(.footnote).foregroundStyle(.secondary) }
            }

            if hasMore && !items.isEmpty && !loading {
                Section {
                    Button("加载第 \(page + 1) 页") {
                        Task { await loadNext() }
                    }
                }
            }
        }
        .navigationTitle(category.name)
        .navigationBarTitleDisplayMode(.inline)
        .task { if items.isEmpty { await loadNext() } }
    }

    private func loadNext() async {
        guard !loading else { return }
        loading = true
        do {
            let result = try await APIClient.shared.videos(of: site, categoryID: category.id, page: page)
            if result.isEmpty {
                hasMore = false
            } else {
                items.append(contentsOf: result)
                page += 1
            }
        } catch {
            self.error = error.localizedDescription
            hasMore = false
        }
        loading = false
    }
}

// MARK: - 搜索结果

struct SearchView: View {
    let site: Site
    let keyword: String

    @State private var items: [VideoItem] = []
    @State private var loading = true
    @State private var error: String?

    var body: some View {
        List {
            if loading {
                Section {
                    HStack(spacing: 10) { ProgressView(); Text("搜索中…").foregroundStyle(.secondary) }
                }
            } else if let error {
                Section { Text(error).foregroundStyle(.secondary) }
            } else if items.isEmpty {
                Section { Text("没有找到「\(keyword)」").foregroundStyle(.secondary) }
            } else {
                Section("\(items.count) 个结果") {
                    ForEach(items) { item in
                        NavigationLink {
                            DetailView(site: site, item: item)
                        } label: {
                            VideoRow(item: item)
                        }
                    }
                }
            }
        }
        .navigationTitle("搜索：\(keyword)")
        .navigationBarTitleDisplayMode(.inline)
        .task { await search() }
    }

    private func search() async {
        do {
            items = try await APIClient.shared.search(keyword, in: site, page: 1)
        } catch {
            self.error = error.localizedDescription
        }
        loading = false
    }
}

// MARK: - 列表行

struct VideoRow: View {
    let item: VideoItem

    var body: some View {
        HStack(spacing: 12) {
            AsyncImage(url: URL(string: item.pic)) { phase in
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
            .frame(width: 56, height: 78)
            .clipShape(RoundedRectangle(cornerRadius: 6))

            VStack(alignment: .leading, spacing: 4) {
                Text(item.name)
                    .font(.headline)
                    .lineLimit(2)
                if !item.remarks.isEmpty {
                    Text(item.remarks)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
        }
        .padding(.vertical, 2)
    }
}
