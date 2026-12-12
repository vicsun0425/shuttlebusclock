import SwiftUI

/// 首页的「通勤故事」卡片：角色 + 当前阶段 + 进度 + 故事文案
struct JourneyCard: View {
    @Binding var stage: JourneyStage
    @State private var pulse = false

    private var mood: MascotMood { MascotMood(stage: stage) }
    private var stageIndex: Int { JourneyStage.allCases.firstIndex(of: stage) ?? 0 }
    private var progress: Double { Double(stageIndex) / 3.0 }

    var body: some View {
        VStack(spacing: 0) {
            // 顶部：标题 + 阶段徽章
            HStack {
                Label("小柴的通勤日记", systemImage: "book.closed.fill")
                    .font(.system(size: 14, weight: .bold))
                    .foregroundStyle(.white.opacity(0.9))
                Spacer()
                Text(stage.rawValue)
                    .font(.system(size: 12, weight: .bold))
                    .foregroundStyle(.black)
                    .padding(.horizontal, 10).padding(.vertical, 5)
                    .background(AppTheme.accent)
                    .clipShape(Capsule())
            }

            // 角色 + 故事文案
            HStack(spacing: 12) {
                MascotView(mood: mood, size: 116)
                    .background(
                        Circle()
                            .fill(AppTheme.accent.opacity(0.12))
                            .frame(width: 116, height: 116)
                            .scaleEffect(pulse ? 1.08 : 1.0)
                    )
                    .animation(.easeInOut(duration: 2.0).repeatForever(autoreverses: true),
                               value: pulse)

                VStack(alignment: .leading, spacing: 8) {
                    Text(storyTitle)
                        .font(.system(size: 17, weight: .bold, design: .rounded))
                        .foregroundStyle(.white)
                    Text(stage.story)
                        .font(.system(size: 12))
                        .foregroundStyle(.white.opacity(0.78))
                        .fixedSize(horizontal: false, vertical: true)

                    // 阶段切换（演示用，正式版由定位驱动）
                    HStack(spacing: 6) {
                        ForEach(JourneyStage.allCases.indices, id: \.self) { i in
                            Circle()
                                .fill(i <= stageIndex ? AppTheme.accent : Color.white.opacity(0.25))
                                .frame(width: 7, height: 7)
                                .scaleEffect(i == stageIndex ? 1.3 : 1.0)
                        }
                    }
                    .padding(.top, 4)
                    .animation(.spring(), value: stageIndex)
                }
                Spacer(minLength: 0)
            }
            .padding(.top, 12)

            // 进度条
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule().fill(Color.white.opacity(0.14)).frame(height: 5)
                    Capsule().fill(AppTheme.accentGradient)
                        .frame(width: geo.size.width * progress, height: 5)
                        .animation(.spring(response: 0.6), value: progress)
                }
            }
            .frame(height: 5)
            .padding(.top, 16)
        }
        .padding(18)
        .background(
            LinearGradient(colors: [Color(hex: "2A2016"), Color(hex: "1C1813")],
                           startPoint: .topLeading, endPoint: .bottomTrailing)
        )
        .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous)
            .stroke(AppTheme.accent.opacity(0.25), lineWidth: 1))
        .onAppear { pulse = true }
        .contentShape(Rectangle())
        .onTapGesture {
            // 点击推进到下一阶段（循环），方便演示故事
            let next = (stageIndex + 1) % JourneyStage.allCases.count
            withAnimation { stage = JourneyStage.allCases[next] }
        }
        .accessibilityLabel("通勤故事卡，当前\(stage.rawValue)。\(stage.story)。点击切换阶段")
    }

    private var storyTitle: String {
        switch stage {
        case .ready: return "出发啦！"
        case .riding: return "我在打盹…"
        case .approaching: return "醒醒，快到了！"
        case .arrived: return "平安到达～"
        }
    }
}
