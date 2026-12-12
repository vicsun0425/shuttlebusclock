import SwiftUI
import AVFoundation
import UIKit
import os

private let vlog = Logger(subsystem: "com.vic.xiaochai.guard", category: "mascotvideo")

// MARK: - 配置：一键回滚 / 状态 → 视频映射

/// A1/A2 视频接入开关。改成 `false` 即回到纯静态图，不需要删资源、不需要改调用处。
///
/// 状态 → 资源的映射已集中到 `MascotSlot`，那里是**所有状态的槽位表**，
/// A3/A4/A6 素材到位后只填那张表，本文件不用改。
enum MascotVideoConfig {
    static var isEnabled: Bool { MascotSlot.isEnabled }

    /// 状态 → 循环视频资源名（不含扩展名）。已存在包内才返回。
    static func loopResource(for state: MascotState) -> String? {
        MascotSlot.availableVideo(for: state)
    }

    /// 状态 → 静态兜底图（视频首帧 poster）。
    static func posterResource(for state: MascotState) -> String? {
        MascotSlot.availablePoster(for: state)
    }
}

// MARK: - AVPlayerLooper 封装

/// 本地 mp4 的静音无缝循环播放层。
///
/// - 任何 mp4 都能循环（播放器行为），不要求首尾帧一致。
/// - 静态图由 `MascotImageView` 垫底，视频首帧就绪后才淡入，加载失败不会白屏。
/// - 进后台暂停、回前台恢复（工程 UIBackgroundModes 只有 location，无后台播放权限）。
struct LoopingVideoView: UIViewRepresentable {
    let url: URL
    let isActive: Bool
    @Binding var isReady: Bool

    func makeCoordinator() -> Coordinator { Coordinator(isReady: $isReady) }

    func makeUIView(context: Context) -> PlayerLayerView {
        let view = PlayerLayerView()
        let playerLayer = view.playerLayer
        playerLayer.videoGravity = .resizeAspectFill

        vlog.info("makeUIView url=\(url.lastPathComponent, privacy: .public)")

        let item = AVPlayerItem(url: url)
        let queue = AVQueuePlayer()
        queue.isMuted = true
        queue.volume = 0
        queue.actionAtItemEnd = .none

        let looper = AVPlayerLooper(player: queue, templateItem: item)
        playerLayer.player = queue

        context.coordinator.queue = queue
        context.coordinator.looper = looper
        context.coordinator.observeFirstFrame(layer: playerLayer)
        context.coordinator.observeItem(item: item, queue: queue)

        if isActive { queue.play() }
        return view
    }

    func updateUIView(_ uiView: PlayerLayerView, context: Context) {
        guard let queue = context.coordinator.queue else { return }
        if isActive {
            // rate 为 0 说明还没在播；play() 幂等，重复调用安全
            if queue.rate == 0 { queue.play() }
        } else {
            queue.pause()
        }
    }

    static func dismantleUIView(_ uiView: PlayerLayerView, coordinator: Coordinator) {
        coordinator.readyObservation = nil
        coordinator.statusObservation = nil
        coordinator.queue?.pause()
        coordinator.looper?.disableLooping()
        uiView.playerLayer.player = nil
    }

    final class PlayerLayerView: UIView {
        override class var layerClass: AnyClass { AVPlayerLayer.self }
        var playerLayer: AVPlayerLayer { layer as! AVPlayerLayer }
    }

    final class Coordinator {
        var queue: AVQueuePlayer?
        var looper: AVPlayerLooper?
        var readyObservation: NSKeyValueObservation?
        var statusObservation: NSKeyValueObservation?
        private let isReady: Binding<Bool>

        init(isReady: Binding<Bool>) { self.isReady = isReady }

        func observeFirstFrame(layer: AVPlayerLayer) {
            readyObservation = layer.observe(\.isReadyForDisplay, options: [.initial, .new]) { [weak self] l, _ in
                guard l.isReadyForDisplay else { return }
                vlog.info("layer isReadyForDisplay=true")
                DispatchQueue.main.async {
                    guard self?.isReady.wrappedValue == false else { return }
                    self?.isReady.wrappedValue = true
                }
            }
        }

        func observeItem(item: AVPlayerItem, queue: AVQueuePlayer) {
            statusObservation = item.observe(\.status, options: [.initial, .new]) { item, _ in
                vlog.info("item status=\(item.status.rawValue, privacy: .public) err=\(String(describing: item.error?.localizedDescription), privacy: .public)")
            }
        }
    }
}
