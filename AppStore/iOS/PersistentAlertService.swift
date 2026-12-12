import Foundation
import AVFoundation
import AudioToolbox
import os

/// 持续提醒服务：到站后**一直**震动 + 响铃，直到用户主动关闭
///
/// ## 为什么需要它
///
/// iOS 的本地通知**做不到持续提醒**：
/// - `content.sound` 只能挂一个音频文件（最长 30 秒）
/// - 系统不提供「持续震动」开关，震动只跟随通知的振动模式，且随通知结束而结束
///
/// 所以「睡着听不到」这个场景，**只能靠 App 自己驱动**：
/// 循环调用系统振动 + 循环播放铃声，并开启 `UIBackgroundModes: audio`
/// 让 App 在锁屏/后台时仍保持活跃。
///
/// ## 停止条件（必须都能停，否则用户会被困住）
/// 1. 通知横幅上的「知道了」按钮
/// 2. 全屏提醒页的上滑关闭 / 关闭按钮
/// 3. 超时兜底（默认 3 分钟，防止 App 被异常杀死后一直响）
@MainActor
final class PersistentAlertService: NSObject, ObservableObject, AVAudioPlayerDelegate {
    static let shared = PersistentAlertService()

    /// 当前是否正在持续提醒
    @Published private(set) var isAlerting = false
    /// 当前提醒的目的地名（诊断面板用）
    @Published private(set) var currentDestination: String = ""

    private let log = Logger(subsystem: "com.vic.xiaochai.guard", category: "alert")
    /// 震动定时器
    private var vibrationTimer: Timer?
    /// 当前震动强度（中断恢复时要用）
    private var currentVibrationStrength: Double = 1.0
    private var audioPlayer: AVAudioPlayer?
    /// 保活播放器：用户关闭铃声时，用极低音量音频维持 App 不被挂起
    /// （否则震动回调也会停）
    private var keepalivePlayer: AVAudioPlayer?
    private var stopWorkItem: DispatchWorkItem?
    /// 音频中断观察者 token
    ///
    /// ⚠️ 旧代码每次 `start()` 都 `addObserver` 且从不移除 —— 提醒触发几次就累积几个观察者，
    /// 一次来电会触发 N 遍 `resumeAfterInterruption()`。必须存 token 并在 stop 时移除。
    private var interruptionObserver: NSObjectProtocol?
    /// 最长持续时长（秒）——兜底，防止关不掉
    private let maxDuration: TimeInterval = 180

    private override init() {
        super.init()
    }

    // MARK: - 开始

    /// 开始持续提醒
    /// - Parameters:
    ///   - destinationName: 目的地名（用于日志与铃声提示）
    ///   - vibrationStrength: 震动强度 0~1（0 = 不震动）
    ///   - soundEnabled: 是否响铃
    func start(destinationName: String,
                vibrationStrength: Double,
                soundEnabled: Bool) {
        // ⚠️ 不能只靠 `guard !isAlerting` 跳过：
        // `isAlerting` 是我们自己的记账，进程被系统挂起/恢复、音频被抢占后
        // 完全可能出现「记账是 false，但播放器/Timer 还活着」的错位状态。
        // 那种情况下旧代码会直接 return，残留的铃声永远停不下来 ——
        // 用户反馈的「点了 Got it 还在响」有一部分就来自这里。
        // 所以先无条件清理一次，再干净启动。
        stop()
        removeInterruptionObserver()

        isAlerting = true
        currentDestination = destinationName
        log.info("持续提醒开始：\(destinationName, privacy: .public) 震动=\(vibrationStrength, privacy: .public) 铃声=\(soundEnabled, privacy: .public)")

        configureAudioSession()
        if soundEnabled {
            startRinging()
        } else {
            // 铃声关了但震动还要继续 → 必须有音频管线在跑，
            // 否则 iOS 会挂起 App，震动回调随之停止。
            startKeepalive()
        }
        if vibrationStrength > 0 {
            startVibrating(strength: vibrationStrength)
        }
        scheduleAutoStop()
    }

    // MARK: - 停止

    /// 停止持续提醒（幂等，可以重复调用）
    ///
    /// ⚠️ **必须无条件执行**，不能 `guard isAlerting else { return }`：
    /// 只要有任意一个播放器 / Timer / 音频会话还活着，就必须停掉。
    /// 「点 Got it 没反应」最常见的原因就是记账状态和实际资源状态不一致。
    func stop() {
        isAlerting = false
        vibrationTimer?.invalidate()
        vibrationTimer = nil
        stopWorkItem?.cancel()
        stopWorkItem = nil
        audioPlayer?.stop()
        audioPlayer = nil
        keepalivePlayer?.stop()
        keepalivePlayer = nil
        currentDestination = ""
        removeInterruptionObserver()
        // ⚠️ 必须停用音频会话：App 在后台时仍持有激活的 playback 会话，
        // 会显得「一直在后台放音频」，审核员会质疑，也会影响其他 App。
        let session = AVAudioSession.sharedInstance()
        try? session.setActive(false, options: .notifyOthersOnDeactivation)
        // 2026-12-02：提醒结束后切回「可混音」会话。
        // 否则 category 停留在 .playback，首页柴犬视频下次播放时会以独占方式
        // 抢占音频，打断后台其他 App 的视频/音乐。与 AppDelegate 启动配置闭环。
        AppDelegate.configureIdleAudioSession()
        log.info("Persistent alert stopped")
    }

    private func removeInterruptionObserver() {
        if let token = interruptionObserver {
            NotificationCenter.default.removeObserver(token)
            interruptionObserver = nil
        }
    }

    // MARK: - 震动

    /// 循环震动
    ///
    /// ## 为什么 Timer 在这里是可靠的
    ///
    /// 一般情况下 `Timer.scheduledTimer` 在 App 进入后台后会停
    /// （主线程 RunLoop 被挂起）。但本 App 有 `UIBackgroundModes: audio`，
    /// 且**音频用 `numberOfLoops = -1` 无限循环播放** ——
    /// iOS 的规则是「音频一直在播 → App 不被挂起」。
    ///
    /// 所以这里的 Timer 在锁屏/后台时依然有效。
    /// （这一点很关键：如果改用「回调里重播」的方式，
    ///   后台播放完一轮后 delegate 可能不再触发，震动就会停。）
    ///
    /// 间隔按强度分档：强度越高，间隔越短（感觉上越急促）。
    private func startVibrating(strength: Double) {
        // 0.25s（强）~ 1.25s（弱）
        currentVibrationStrength = strength
        let interval = 1.25 - min(max(strength, 0), 1) * 1.0
        vibrateOnce()
        vibrationTimer = Timer.scheduledTimer(withTimeInterval: interval, repeats: true) { _ in
            Task { @MainActor in self.vibrateOnce() }
        }
    }

    private func vibrateOnce() {
        // 系统默认振动（跟随设备的振动模式）
        AudioServicesPlaySystemSound(SystemSoundID(kSystemSoundID_Vibrate))
    }

    // MARK: - 铃声

    /// 配置音频会话（后台播放 + 静音开关跟随系统）
    private func configureAudioSession() {
        let session = AVAudioSession.sharedInstance()
        do {
            // .playback：锁屏时也能出声，且**设备静音时仍然出声**
            //（对「睡着叫不醒」是优点，但用户可能觉得吵 → 设置页有说明）
            // .duckOthers：压低其他 App 音量但不打断
            try session.setCategory(.playback,
                                    mode: .default,
                                    options: [.duckOthers])
            try session.setActive(true)
        } catch {
            log.error("音频会话配置失败：\(error.localizedDescription, privacy: .public)")
        }

        // 音频会话被中断（来电、其他 App 抢占）后要能恢复 ——
        // 否则用户接个电话，到站提醒就永久静默了。
        // ⚠️ token 必须存下来：stop() 时要移除，否则观察者会随每次提醒无限累积。
        interruptionObserver = NotificationCenter.default.addObserver(
            forName: AVAudioSession.interruptionNotification,
            object: session,
            queue: .main
        ) { [weak self] note in
            guard let self else { return }
            let typeValue = note.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt
            let type = typeValue.flatMap { AVAudioSession.InterruptionType(rawValue: $0) }
            switch type {
            case .began:
                self.log.info("Audio session interrupted")
            case .ended:
                let optionsValue = note.userInfo?[AVAudioSessionInterruptionOptionKey] as? UInt
                let options = optionsValue.flatMap { AVAudioSession.InterruptionOptions(rawValue: $0) }
                if options?.contains(.shouldResume) == true {
                    Task { @MainActor in self.resumeAfterInterruption() }
                }
            default:
                break
            }
        }
    }

    /// 中断结束后恢复铃声与震动
    private func resumeAfterInterruption() {
        guard isAlerting else { return }
        log.info("Audio session resumed, restarting alert tone")
        try? AVAudioSession.sharedInstance().setActive(true)
        if audioPlayer == nil {
            startRinging()
        } else {
            audioPlayer?.play()
        }
        // 中断期间 Timer 可能已被系统停掉，这里重启一次
        if vibrationTimer == nil {
            startVibrating(strength: currentVibrationStrength)
        }
    }

    /// 循环播放铃声
    private func startRinging() {
        // 工程自带的到站提示音（三音阶 C5-E5-G5-C6）。
        // 用自己的资源而不是系统音效 ID：系统 ID 属于未公开 API，上架有风险。
        guard let soundURL = Bundle.main.url(forResource: "arrival_alert",
                                            withExtension: "caf") else {
            log.error("arrival_alert.caf not found in bundle, falling back to system sound")
            AudioServicesPlaySystemSound(SystemSoundID(1104))
            return
        }
        do {
            let player = try AVAudioPlayer(contentsOf: soundURL)
            // ⚠️ numberOfLoops = -1 必须是无限循环：
            // 音频连续播放由**系统**保证，不依赖 App 回调
            // （后台播放完一轮后 delegate 可能不再触发）。
            // 音频不停 → iOS 不挂起 App → 震动 Timer 才能继续跑。
            player.numberOfLoops = -1
            player.delegate = self
            player.volume = 1.0
            player.prepareToPlay()
            player.play()
            audioPlayer = player
            log.info("铃声开始播放：\(soundURL.lastPathComponent, privacy: .public)")
        } catch {
            log.error("铃声播放失败：\(error.localizedDescription, privacy: .public)")
            AudioServicesPlaySystemSound(SystemSoundID(1104))
        }
    }

    /// 启动保活音频（用户关闭铃声时用）
    ///
    /// 极低音量（-50 dBFS）的人耳听不到的 200Hz 驻波，
    /// 目的只是让音频管线持续有输出 → iOS 不挂起 App → 震动回调继续。
    ///
    /// 为什么需要：`audio` 后台模式的前提是「音频还在播」，
    /// 音频一停，App 立刻被挂起，那时震动回调也不会再触发。
    /// 用户如果关掉铃声又想要震动，就靠这个撑住。
    private func startKeepalive() {
        guard let url = Bundle.main.url(forResource: "keepalive", withExtension: "caf") else {
            log.error("keepalive.caf not found in bundle; vibration may stop in background")
            return
        }
        do {
            let player = try AVAudioPlayer(contentsOf: url)
            // 同样必须无限循环：音频不断 → App 不挂起 → 震动继续
            player.numberOfLoops = -1
            player.delegate = self
            player.volume = 0.003     // 极低，人耳听不到
            player.prepareToPlay()
            player.play()
            keepalivePlayer = player
            log.info("Keepalive audio started (silent, for background vibration)")
        } catch {
            log.error("Keepalive audio failed: \(error.localizedDescription, privacy: .public)")
        }
    }

    // MARK: - AVAudioPlayerDelegate

    /// 音频播完一整轮 → 震动 + 重播
    ///
    /// 这是让「锁屏后仍持续震动」的关键：
    /// `audio` 后台模式下音频在播，App 就不会被挂起，
    /// 这个回调在锁屏/后台同样会触发（Timer 不会）。
    nonisolated func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) {
        // 正常情况下 numberOfLoops = -1 不会走到这里（系统自己循环）。
        // 这里只做兜底：如果播放意外结束（比如被中断），把它接上，
        // 避免音频一停 App 就被挂起、震动随之停止。
        Task { @MainActor in
            guard self.isAlerting else { return }
            if player === self.audioPlayer {
                self.audioPlayer?.play()
            } else if player === self.keepalivePlayer {
                self.keepalivePlayer?.play()
            }
        }
    }

    // MARK: - 自动停止兜底

    /// 超时自动停止（防止 App 异常时一直响）
    private func scheduleAutoStop() {
        let work = DispatchWorkItem { [weak self] in
            Task { @MainActor in
                self?.log.info("Persistent alert auto-stopped on timeout")
                self?.stop()
            }
        }
        stopWorkItem = work
        DispatchQueue.main.asyncAfter(deadline: .now() + maxDuration, execute: work)
    }
}
