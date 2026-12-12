import SwiftUI

/// 柴犬状态：与 App 真实状态绑定，而非独立贴纸
enum MascotState: String, CaseIterable {
    case ready      // 就绪睁眼（alert 图）
    case riding     // 乘车打盹（sleeping 图）
    case approaching // 快到站惊醒（alert 图 + 动效）
    case arrived    // 安全到达（sleeping 图 + 开心文案）

    var imageName: String {
        switch self {
        case .ready, .approaching: return "mascot_alert"
        case .riding, .arrived:    return "mascot_sleeping"
        }
    }

    var statusLine: String {
        switch self {
        case .ready:       return "小柴已就绪，上车就交给你啦"
        case .riding:      return "小柴在打盹，替你盯着距离"
        case .approaching: return "小柴醒啦！准备好下车"
        case .arrived:     return "平安到达，小柴松了口气"
        }
    }

    var badge: String {
        switch self {
        case .ready:       return "待命中"
        case .riding:      return "守护中"
        case .approaching: return "快到站"
        case .arrived:     return "已到达"
        }
    }

    var badgeColor: Color {
        switch self {
        case .ready:       return AppTheme.info
        case .riding:      return AppTheme.success
        case .approaching: return AppTheme.warning
        case .arrived:     return AppTheme.success
        }
    }
}

/// 从 bundle 显式加载图片（Image(name) 对根目录 jpg 解析不稳定）
func bundledImage(_ name: String) -> UIImage? {
    if let path = Bundle.main.path(forResource: name, ofType: "jpg"),
       let img = UIImage(contentsOfFile: path) {
        return img
    }
    return UIImage(named: name)
}

/// 大图柴犬主视觉：图片随状态切换，带呼吸/惊醒动效
struct MascotImageView: View {
    let state: MascotState
    var size: CGFloat = 150
    @State private var animate = false

    var body: some View {
        ZStack(alignment: .bottomTrailing) {
            if let uiImage = bundledImage(state.imageName) {
                Image(uiImage: uiImage)
                    .resizable()
                    .scaledToFill()
                    .frame(width: size, height: size)
                    .clipped()
                    .clipShape(RoundedRectangle(cornerRadius: size * 0.22, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: size * 0.22, style: .continuous)
                        .stroke(Color.white.opacity(0.14), lineWidth: 1))
                    .scaleEffect(state == .approaching && animate ? 1.04 : 1.0)
                    .animation(
                        state == .approaching
                            ? .easeInOut(duration: 0.6).repeatForever(autoreverses: true)
                            : .default,
                        value: animate
                    )
            } else {
                ZStack {
                    AppTheme.card
                    Image(systemName: "dog.circle.fill")
                        .font(.system(size: size * 0.4))
                        .foregroundStyle(AppTheme.accent)
                }
                .frame(width: size, height: size)
                .clipShape(RoundedRectangle(cornerRadius: size * 0.22, style: .continuous))
            }

            // 状态徽标
            Text(state.badge)
                .font(.system(size: 11, weight: .bold))
                .foregroundStyle(.white)
                .padding(.horizontal, 10).padding(.vertical, 5)
                .background(state.badgeColor)
                .clipShape(Capsule())
                .offset(x: 4, y: 4)
        }
        .onAppear { animate = true }
        .accessibilityLabel("柴犬状态：\(state.statusLine)")
    }
}
