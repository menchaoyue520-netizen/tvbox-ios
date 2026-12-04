# TVBox iOS（侧载版）

一个自用的 TVBox 风格 iOS 客户端：**空壳 + 你导入的 JSON 接口**，支持分类浏览、聚合搜索、详情选集、m3u8/mp4 播放、直播源、收藏与历史。

不含任何影视资源，也不内置任何第三方源配置。

## 2.0 能力

- 配置兼容：单仓 `sites`、多仓 `urls`（自动展开子仓）、直播 `lives`
- 站点按仓分组，可单独启用 / 停用 / 删除；失效站点 6 小时内跳过聚合搜索
- 聚合搜索：并发搜全部启用站点，按站点分组展示结果
- 播放器：倍速（0.5–2.0）、断点续播、自动下一集、选集切换、双击左右快退/快进 15 秒、横滑拖进度、画面填充切换、进度条记忆
- 直播：m3u / TVBox txt 两种列表解析，按分组展示频道
- 海报墙网格 + 无限滚动 + 下拉刷新
- 播放偏好（自动下一集、记住进度、默认倍速）可在设置里改

不支持需要 jar 插件解析的 spider 源，iOS 不允许动态加载外部代码，这层做不了。

---

## 目录结构

```
TVBox-iOS/
├─ Sources/               # 全部源码（SwiftUI）
│  ├─ TVBoxApp.swift      # 入口
│  ├─ ContentView.swift   # 主界面 / 站点列表 / 添加配置
│  ├─ BrowseView.swift    # 分类、影片列表、搜索
│  ├─ DetailView.swift    # 详情、选集、AVPlayer 播放
│  ├─ LibraryView.swift   # 收藏 / 历史 / 设置
│  ├─ AppStore.swift      # 状态与本地持久化
│  ├─ APIClient.swift     # 苹果CMS JSON 接口封装
│  └─ Models.swift        # 数据模型
├─ project.yml            # XcodeGen 工程描述（不用手写 pbxproj）
├─ codemagic.yaml         # Codemagic 云构建：产出未签名 ipa（推荐）
└─ .github/workflows/build.yml   # GitHub Actions 版本，二选一
```

要求：iOS 16.0+，iPhone / iPad 通用。

---

## 第一步：用 Codemagic 免费额度编出 ipa

Codemagic 个人免费版每月给 **500 分钟 macOS M2 机器时间**，按月刷新，不绑卡。这个工程一次构建大约 3–6 分钟，够跑一百次左右。

1. 把整个目录推到 **GitHub / GitLab / Bitbucket** 任意一个仓库（Codemagic 要连一个 Git 仓库，这里只是托管代码，不需要用它的 Actions）。
2. 打开 <https://codemagic.io>，用 GitHub 账号登录，`Add application` → 选中这个仓库。
3. Codemagic 检测到根目录的 `codemagic.yaml`，会列出 workflow **「TVBox 未签名 IPA」**。点 `Start new build`，保持默认选中这个 workflow。
4. 构建跑完，在构建详情页的 **Artifacts** 里下载 `TVBox.ipa`（未签名，正常现象）。

`codemagic.yaml` 里做三件事：`brew install xcodegen` 生成工程 → `xcodebuild` 关掉签名编译 → 把 `.app` 塞进 `Payload/` 压成 ipa。

常见卡点：

- 报 `xcodegen: command not found`：说明 brew 那步失败了，重跑一次构建即可（Codemagic 机器每次都是干净的）。
- 构建成功但 artifacts 是空的：确认 `codemagic.yaml` 在**仓库根目录**，不是套在子文件夹里。
- 报 scheme 找不到：`project.yml` 里的 `schemes: TVBox` 被改过；保持名字一致，或改用 `-target TVBox`。

> 备用方案：不想用 Codemagic 就用仓库里的 GitHub Actions（免费 macOS runner 公开仓库不限时长）。两条流水线产物一样。

自己有 Mac 的话更简单：`brew install xcodegen && xcodegen generate`，Xcode 打开 `TVBox.xcodeproj`，连手机 Run，Xcode 自动用你的 Apple ID 签名。

---

## 第二步：用 Sideloadly 侧载（Windows）

1. 装 **Sideloadly**（sideloadly.io）。Windows 还要装**官网版 iTunes**和 **iCloud**（不要 Microsoft Store 版），否则识别不到设备。
2. 数据线连 iPhone，手机上点“信任此电脑”。
3. 打开 Sideloadly，把 `TVBox.ipa` 拖进去（或点 IPA 按钮选）。
4. 填你的 Apple ID（免费账号即可），点 Start，可能要输双重认证验证码。
5. 装完去 **设置 → 通用 → VPN 与设备管理**，点你的 Apple ID → 信任。
6. iOS 16 以上还要开 **设置 → 隐私与安全性 → 开发者模式**，打开后重启手机。
7. 桌面出现 TVBox，打开就能用。

免费 Apple ID 的限制：**7 天过期**（到期用同一账号重签一次，Sideloadly 有自动续签）、**同时最多 3 个自签应用**。付费开发者账号（99 美元/年）是一年、无数量限制。

---

## 第三步：导入源

App 里点右上「+」，两种方式：

- **网络地址**：填 TVBox 格式配置的 URL，形如：

```json
{
  "sites": [
    {
      "key": "demo",
      "name": "示例站点",
      "type": 3,
      "api": "https://example.com/api.php/provide/vod/"
    }
  ]
}
```

- **粘贴 JSON**：直接把上面这段贴进去。

`type` 为 1 或 3（苹果CMS JSON 接口）才可用，`type: 0` 的 XML 接口本客户端不支持，站点会置灰。

导入后点站点 → 选分类 / 搜索 → 点影片 → 选集播放。播放器是系统 AVPlayer，支持 m3u8 直播源和 mp4 直链。

---

## 已知边界

- 只支持 **直连 m3u8 / mp4** 的播放地址。需要二次解析的网页链接、需要 Java 爬虫（spider jar）的源跑不了——iOS 上无法运行 TVBox 的 jar 插件。
- 不支持 TVBox 的 `type: 0` XML 接口、不支持直播源的 `lives` 字段、不支持豆瓣推荐接口。
- 部分站点列表接口要 `ac=videolist` 而不是 `ac=detail`，遇到空列表可以改 `APIClient.swift` 里的参数试一下。

---

## 合规提醒

客户端本身是通用播放器。**只导入你自己有权访问的源**（自建 Emby/Jellyfin、运营商 IPTV、你自己部署的接口等）。导入来源不明的影视接口，风险由使用者自己承担。
