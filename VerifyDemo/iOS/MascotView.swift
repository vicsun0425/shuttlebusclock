import SwiftUI

/// 通勤旅程的四个阶段
enum JourneyStage: String, CaseIterable, Identifiable {
    case ready = "准备出发"
    case riding = "乘车途中"
    case approaching = "快到站了"
    case arrived = "安全到达"

    var id: String { rawValue }

    var story: String {
        switch self {
        case .ready: return "小柴已经就绪，上车后它就交给你啦"
        case .riding: return "小柴在打盹，帮你盯着距离"
        case .approaching: return "小柴醒啦！准备好下车"
        case .arrived: return "平安到家，小柴为你松了口气"
        }
    }
}

/// 柴犬表情状态（与旅程阶段对应，但独立以便动画切换）
enum MascotMood: Equatable {
    case cheerful   // 出发：睁眼微笑
    case sleeping   // 途中：闭眼打盹 + Zzz
    case alert      // 快到站：惊醒、耳朵竖起
    case happy      // 到达：眯眼笑

    init(stage: JourneyStage) {
        switch stage {
        case .ready: self = .cheerful
        case .riding: self = .sleeping
        case .approaching: self = .alert
        case .arrived: self = .happy
        }
    }
}

/// 卡通柴犬角色：纯 SwiftUI 矢量绘制，支持四种表情与呼吸动画
struct MascotView: View {
    let mood: MascotMood
    var size: CGFloat = 160
    var showZzz: Bool = true

    @State private var breathing = false
    @State private var zzzPhase = false

    private let furLight = Color(hex: "FFD9A0")
    private let furMid = Color(hex: "F5A23C")
    private let furDark = Color(hex: "D9762A")
    private let cream = Color(hex: "FFF3DC")
    private let ink = Color(hex: "3A2A1E")

    var body: some View {
        ZStack {
            // Zzz 气泡（打盹时）
            if mood == .sleeping && showZzz {
                zzzBubble
            }

            // 主体（呼吸缩放）
            ZStack {
                // 耳朵（惊醒时竖起）
                ears
                // 头
                head
                // 口鼻区
                muzzle
                // 眼睛
                eyes
                // 鼻子
                nose
                // 嘴
                mouth
                // 腮红
                blush
            }
            .scaleEffect(breathing ? 1.02 : 1.0)
            .animation(.easeInOut(duration: mood == .sleeping ? 1.8 : 1.2)
                .repeatForever(autoreverses: true), value: breathing)
            // 内容按 200×200 坐标绘制，按传入尺寸等比缩放
            .scaleEffect(size / 200)
        }
        .frame(width: size, height: size)
        .clipped()
        .onAppear { breathing = true; zzzPhase = true }
    }

    // MARK: - 耳朵
    private var ears: some View {
        ZStack {
            // 左耳
            earShape
                .rotationEffect(.degrees(mood == .alert ? -14 : 8), anchor: .bottom)
                .offset(x: -40, y: mood == .alert ? -2 : 4)
            // 右耳
            earShape
                .rotationEffect(.degrees(mood == .alert ? 14 : -8), anchor: .bottom)
                .offset(x: 40, y: mood == .alert ? -2 : 4)
        }
        .animation(.spring(response: 0.45, dampingFraction: 0.6), value: mood)
    }

    private var earShape: some View {
        ZStack {
            Path { p in
                p.move(to: CGPoint(x: 0, y: 30))
                p.addQuadCurve(to: CGPoint(x: -20, y: -34), control: CGPoint(x: -26, y: -10))
                p.addQuadCurve(to: CGPoint(x: 22, y: -28), control: CGPoint(x: 22, y: -12))
                p.addQuadCurve(to: CGPoint(x: 0, y: 30), control: CGPoint(x: 20, y: 14))
            }
            .fill(furMid)
            Path { p in
                p.move(to: CGPoint(x: 0, y: 16))
                p.addQuadCurve(to: CGPoint(x: -10, y: -22), control: CGPoint(x: -14, y: -4))
                p.addQuadCurve(to: CGPoint(x: 12, y: -18), control: CGPoint(x: 12, y: -4))
                p.addQuadCurve(to: CGPoint(x: 0, y: 16), control: CGPoint(x: 10, y: 4))
            }
            .fill(Color(hex: "E88B5A").opacity(0.7))
        }
        .frame(width: 60, height: 70)
    }

    // MARK: - 头
    private var head: some View {
        ZStack {
            Ellipse()
                .fill(LinearGradient(colors: [furLight, furMid],
                                     startPoint: .top, endPoint: .bottom))
                .frame(width: 132, height: 122)
            // 头顶高光
            Ellipse()
                .fill(Color.white.opacity(0.18))
                .frame(width: 70, height: 30)
                .offset(x: -18, y: -38)
        }
        .offset(y: -8)
    }

    // MARK: - 口鼻区（奶油色）
    private var muzzle: some View {
        ZStack {
            Ellipse().fill(cream).frame(width: 78, height: 58)
            Ellipse().fill(Color.white.opacity(0.5)).frame(width: 40, height: 24)
                .offset(y: -10)
        }
        .offset(x: 0, y: 20)
    }

    // MARK: - 眼睛
    @ViewBuilder
    private var eyes: some View {
        switch mood {
        case .sleeping:
            // 闭眼：两条下弯弧线
            HStack(spacing: 40) {
                closedEye
                closedEye
            }
            .offset(y: -4)
        case .happy:
            // 眯眼笑：两条上弯弧线
            HStack(spacing: 40) {
                happyEye
                happyEye
            }
            .offset(y: -4)
        case .alert, .cheerful:
            HStack(spacing: 40) {
                openEye
                openEye
            }
            .offset(y: -4)
        }
    }

    private var openEye: some View {
        ZStack {
            Ellipse().fill(ink).frame(width: mood == .alert ? 18 : 14,
                                      height: mood == .alert ? 22 : 18)
            Circle().fill(.white).frame(width: 5, height: 5).offset(x: -3, y: -4)
        }
    }

    private var closedEye: some View {
        Path { p in
            p.move(to: CGPoint(x: 0, y: 0))
            p.addQuadCurve(to: CGPoint(x: 18, y: 0), control: CGPoint(x: 9, y: 10))
        }
        .stroke(ink, style: StrokeStyle(lineWidth: 3.5, lineCap: .round))
        .frame(width: 18, height: 12)
    }

    private var happyEye: some View {
        Path { p in
            p.move(to: CGPoint(x: 0, y: 6))
            p.addQuadCurve(to: CGPoint(x: 18, y: 6), control: CGPoint(x: 9, y: -6))
        }
        .stroke(ink, style: StrokeStyle(lineWidth: 3.5, lineCap: .round))
        .frame(width: 18, height: 12)
    }

    // MARK: - 鼻子
    private var nose: some View {
        Ellipse()
            .fill(ink)
            .frame(width: 16, height: 12)
            .offset(y: 18)
    }

    // MARK: - 嘴
    @ViewBuilder
    private var mouth: some View {
        switch mood {
        case .alert:
            // 惊讶：小椭圆嘴
            Ellipse().fill(ink.opacity(0.85)).frame(width: 12, height: 14)
                .offset(y: 38)
        case .sleeping:
            // 打盹：小弧线
            Path { p in
                p.move(to: CGPoint(x: -7, y: 0))
                p.addQuadCurve(to: CGPoint(x: 7, y: 0), control: CGPoint(x: 0, y: 5))
            }
            .stroke(ink, style: StrokeStyle(lineWidth: 2.5, lineCap: .round))
            .offset(y: 34)
        case .cheerful, .happy:
            // 微笑：w 形
            Path { p in
                p.move(to: CGPoint(x: -12, y: 0))
                p.addQuadCurve(to: CGPoint(x: 0, y: 6), control: CGPoint(x: -6, y: 7))
                p.addQuadCurve(to: CGPoint(x: 12, y: 0), control: CGPoint(x: 6, y: 7))
            }
            .stroke(ink, style: StrokeStyle(lineWidth: 2.8, lineCap: .round))
            .offset(y: 32)
        }
    }

    // MARK: - 腮红
    private var blush: some View {
        HStack(spacing: 84) {
            Ellipse().fill(Color(hex: "FF8FA3").opacity(0.45)).frame(width: 18, height: 10)
            Ellipse().fill(Color(hex: "FF8FA3").opacity(0.45)).frame(width: 18, height: 10)
        }
        .offset(y: 18)
    }

    // MARK: - Zzz
    private var zzzBubble: some View {
        ZStack {
            Text("z")
                .font(.system(size: 20, weight: .bold, design: .rounded))
                .foregroundStyle(AppTheme.accent.opacity(0.9))
                .offset(x: 60, y: -66)
                .opacity(zzzPhase ? 1 : 0.3)
                .scaleEffect(zzzPhase ? 1.1 : 0.8)
            Text("z")
                .font(.system(size: 15, weight: .bold, design: .rounded))
                .foregroundStyle(AppTheme.accent.opacity(0.7))
                .offset(x: 78, y: -84)
                .opacity(zzzPhase ? 0.4 : 1)
                .scaleEffect(zzzPhase ? 0.85 : 1.05)
        }
        .animation(.easeInOut(duration: 1.4).repeatForever(autoreverses: true), value: zzzPhase)
    }
}
