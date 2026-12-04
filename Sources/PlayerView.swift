import SwiftUI
import AVKit
import AVFoundation
import UIKit

/// 播放内核状态
final class PlayerModel: ObservableObject {
    let player = AVPlayer()
    @Published var isPlaying = false
    @Published var position: Double = 0
    @Published var duration: Double = 0
    @Published var speed: Double = 1.0
    @Published var failed = false

    private var timeObserver: Any?
    private var endObserver: NSObjectProtocol?
    private var itemStatusObserver: NSKeyValueObservation?
    private var endHandler: (() -> Void)?

    init() {
        timeObserver = player.addPeriodicTimeObserver(
            forInterval: CMTime(seconds: 1, preferredTimescale: 600), queue: .main
        ) { [weak self] time in
            guard let self else { return }
            self.position = time.seconds.isFinite ? time.seconds : 0
            let d = self.player.currentItem?.duration.seconds ?? 0
            if d.isFinite, d > 0 { self.duration = d }
            self.isPlaying = self.player.rate > 0
        }
        endObserver = NotificationCenter.default.addObserver(
            forName: .AVPlayerItemDidPlayToEndTime, object: nil, queue: .main
        ) { [weak self] _ in
            self?.endHandler?()
        }
    }

    deinit {
        if let timeObserver { player.removeTimeObserver(timeObserver) }
        if let endObserver { NotificationCenter.default.removeObserver(endObserver) }
    }

    func load(url: URL, startAt: Double, speed: Double, onEnd: @escaping () -> Void) {
        failed = false
        endHandler = onEnd
        let asset = AVURLAsset(url: url, options: [
            "AVURLAssetHTTPHeaderFieldsKey": ["User-Agent": "Mozilla/5.0 (iPhone; CPU iPhone OS 17_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.0 Mobile/15E148 Safari/604.1"]
        ])
        let item = AVPlayerItem(asset: asset)
        itemStatusObserver = item.observe(\.status, options: [.new]) { [weak self] item, _ in
            guard item.status == .failed else { return }
            DispatchQueue.main.async { self?.failed = true }
        }
        player.replaceCurrentItem(with: item)
        self.speed = speed
        if startAt > 1 {
            player.seek(to: CMTime(seconds: startAt, preferredTimescale: 600),
                        toleranceBefore: .zero, toleranceAfter: .zero)
        }
        player.play()
        player.rate = Float(speed)
        isPlaying = true
    }

    func toggle() {
        if player.rate > 0 {
            player.pause()
        } else {
            player.play()
            player.rate = Float(speed)
        }
        isPlaying = player.rate > 0
    }

    func seek(_ seconds: Double) {
        let target = min(max(seconds, 0), max(duration - 1, 0))
        player.seek(to: CMTime(seconds: target, preferredTimescale: 600),
                    toleranceBefore: .zero, toleranceAfter: .zero)
        position = target
    }

    func setSpeed(_ value: Double) {
        speed = value
        if player.rate > 0 { player.rate = Float(value) }
    }

    func stop() {
        player.pause()
        player.replaceCurrentItem(with: nil)
    }
}

/// AVPlayerLayer 宿主
struct PlayerSurface: UIViewRepresentable {
    let player: AVPlayer
    let fill: Bool

    func makeUIView(context: Context) -> PlayerUIView {
        let view = PlayerUIView()
        view.backgroundColor = .black
        view.playerLayer.player = player
        view.playerLayer.videoGravity = fill ? .resizeAspectFill : .resizeAspect
        return view
    }

    func updateUIView(_ uiView: PlayerUIView, context: Context) {
        uiView.playerLayer.player = player
        uiView.playerLayer.videoGravity = fill ? .resizeAspectFill : .resizeAspect
    }
}

final class PlayerUIView: UIView {
    override class var layerClass: AnyClass { AVPlayerLayer.self }
    var playerLayer: AVPlayerLayer { layer as! AVPlayerLayer }
}

// MARK: - 播放页

struct PlayerView: View {
    let site: Site
    let item: VideoItem
    let episodes: [Episode]
    let startIndex: Int

    @EnvironmentObject var store: AppStore
    @Environment(\.dismiss) private var dismiss

    @StateObject private var model = PlayerModel()
    @State private var index: Int
    @State private var fill = false
    @State private var showControls = true
    @State private var dragOffset: Double = 0
    @State private var hideTask: Task<Void, Never>?

    init(site: Site, item: VideoItem, episodes: [Episode], startIndex: Int) {
        self.site = site
        self.item = item
        self.episodes = episodes
        self.startIndex = startIndex
        _index = State(initialValue: startIndex)
    }

    private var current: Episode? {
        guard index >= 0, index < episodes.count else { return nil }
        return episodes[index]
    }

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()

            PlayerSurface(player: model.player, fill: fill)
                .ignoresSafeArea()

            gestureLayer

            if model.failed {
                VStack(spacing: 10) {
                    Image(systemName: "play.slash").font(.largeTitle).foregroundStyle(.white.opacity(0.7))
                    Text("这个地址播不了（源失效或 iOS 不支持该格式）")
                        .font(.footnote).foregroundStyle(.white.opacity(0.8))
                    HStack(spacing: 16) {
                        Button("重试") { loadCurrent(resume: true) }
                            .buttonStyle(.borderedProminent)
                        if index + 1 < episodes.count {
                            Button("下一集") { play(index: index + 1) }
                                .buttonStyle(.bordered)
                                .tint(.white)
                        }
                    }
                }
            }

            controls
                .opacity(showControls ? 1 : 0)
                .animation(.easeInOut(duration: 0.2), value: showControls)
        }
        .navigationBarBackButtonHidden(true)
        .statusBar(hidden: !showControls)
        .onAppear { loadCurrent(resume: true) }
        .onDisappear {
            store.updateProgress(item: item, episodeIndex: index,
                                 time: model.position, duration: model.duration)
            model.stop()
        }
    }

    // MARK: 手势层

    private var gestureLayer: some View {
        HStack(spacing: 0) {
            Color.clear.contentShape(Rectangle())
                .onTapGesture(count: 2) { skip(-15) }
                .onTapGesture { toggleControls() }
            Color.clear.contentShape(Rectangle())
                .onTapGesture(count: 2) { skip(15) }
                .onTapGesture { toggleControls() }
        }
        .gesture(
            DragGesture(minimumDistance: 24)
                .onChanged { value in
                    if abs(value.translation.width) > abs(value.translation.height) {
                        dragOffset = Double(value.translation.width) / 6
                    }
                }
                .onEnded { value in
                    if abs(value.translation.width) > abs(value.translation.height),
                       abs(dragOffset) > 3 {
                        model.seek(model.position + dragOffset)
                    }
                    dragOffset = 0
                }
        )
    }

    // MARK: 控制条

    private var controls: some View {
        VStack {
            HStack(spacing: 12) {
                Button {
                    dismiss()
                } label: {
                    Image(systemName: "chevron.left").font(.headline).foregroundStyle(.white)
                }

                VStack(alignment: .leading, spacing: 2) {
                    Text(item.name).font(.subheadline.bold()).foregroundStyle(.white).lineLimit(1)
                    Text(current?.name ?? "").font(.caption2).foregroundStyle(.white.opacity(0.7))
                }

                Spacer()

                if index + 1 < episodes.count {
                    Button {
                        play(index: index + 1)
                    } label: {
                        Label("下一集", systemImage: "forward.end.fill")
                            .font(.caption)
                            .foregroundStyle(.white)
                    }
                }
            }
            .padding(.horizontal, 14)
            .padding(.top, 8)

            Spacer()

            if dragOffset != 0 {
                Text(String(format: "%@ %d 秒", dragOffset > 0 ? "快进" : "快退", Int(abs(dragOffset))))
                    .font(.footnote.bold())
                    .foregroundStyle(.white)
                    .padding(8)
                    .background(.black.opacity(0.6))
                    .clipShape(Capsule())
            }

            VStack(spacing: 4) {
                Slider(
                    value: Binding(
                        get: { model.position },
                        set: { model.seek($0) }
                    ),
                    in: 0...max(model.duration, 1)
                )
                .tint(.white)

                HStack {
                    Text(timeText(model.position)).font(.caption2).foregroundStyle(.white.opacity(0.8))
                    Spacer()
                    Text(timeText(model.duration)).font(.caption2).foregroundStyle(.white.opacity(0.8))
                }

                HStack(spacing: 22) {
                    Button {
                        model.toggle()
                    } label: {
                        Image(systemName: model.isPlaying ? "pause.fill" : "play.fill")
                            .font(.title3).foregroundStyle(.white)
                            .frame(width: 44, height: 40)
                    }

                    Menu {
                        ForEach([0.5, 0.75, 1.0, 1.25, 1.5, 2.0], id: \.self) { rate in
                            Button {
                                model.setSpeed(rate)
                                store.defaultSpeed = rate
                                store.save()
                            } label: {
                                Text(rate == 1.0 ? "正常 1.0x" : "\(rate)x")
                            }
                        }
                    } label: {
                        Text(String(format: "%.2gx", model.speed))
                            .font(.caption.bold())
                            .foregroundStyle(.white)
                            .frame(width: 44, height: 40)
                    }

                    Button {
                        fill.toggle()
                    } label: {
                        Image(systemName: fill ? "rectangle.arrowtriangle.2.inward" : "rectangle.arrowtriangle.2.outward")
                            .foregroundStyle(.white)
                            .frame(width: 44, height: 40)
                    }

                    Spacer()

                    Menu {
                        ForEach(episodes) { ep in
                            Button("\(ep.name)\(ep.index == index ? "  ✓" : "")") {
                                play(index: ep.index)
                            }
                        }
                    } label: {
                        Label("选集", systemImage: "list.bullet")
                            .font(.caption)
                            .foregroundStyle(.white)
                            .frame(height: 40)
                    }
                }

                if model.duration > 0 && model.position / model.duration > 0.92 && index + 1 < episodes.count && store.autoNextEpisode {
                    // 快结束时轻提示，播完会自动跳下一集
                    Text("即将播放：\(episodes[index + 1].name)")
                        .font(.caption2)
                        .foregroundStyle(.white.opacity(0.7))
                }
            }
            .padding(.horizontal, 14)
            .padding(.bottom, 10)
        }
    }

    private func timeText(_ seconds: Double) -> String {
        guard seconds.isFinite, seconds >= 0 else { return "--:--" }
        let total = Int(seconds)
        let h = total / 3600
        let m = (total % 3600) / 60
        let s = total % 60
        if h > 0 { return String(format: "%d:%02d:%02d", h, m, s) }
        return String(format: "%02d:%02d", m, s)
    }

    // MARK: 播放控制

    private func toggleControls() {
        showControls.toggle()
        guard showControls else { return }
        hideTask?.cancel()
        hideTask = Task {
            try? await Task.sleep(nanoseconds: 4_000_000_000)
            guard !Task.isCancelled else { return }
            await MainActor.run { showControls = false }
        }
    }

    private func skip(_ seconds: Double) {
        model.seek(model.position + seconds)
        toggleControls()
    }

    private func play(index newIndex: Int) {
        guard newIndex >= 0, newIndex < episodes.count else { return }
        store.updateProgress(item: item, episodeIndex: index,
                             time: model.position, duration: model.duration)
        index = newIndex
        loadCurrent(resume: false)
    }

    private func loadCurrent(resume: Bool) {
        guard let ep = current, let url = URL(string: ep.url) else { return }
        var startAt: Double = 0
        if resume, store.resumePlayback,
           let p = store.progress(for: item), p.episodeIndex == index {
            startAt = p.time
        }
        let showNext = store.autoNextEpisode
        model.load(url: url, startAt: startAt, speed: store.defaultSpeed) { [self] in
            store.updateProgress(item: item, episodeIndex: index,
                                 time: model.duration, duration: model.duration)
            if showNext, index + 1 < episodes.count {
                play(index: index + 1)
            }
        }
        toggleControls()
    }
}
