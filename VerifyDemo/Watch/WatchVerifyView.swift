import SwiftUI

/// 小柴守站 Watch 版：手表端提醒主界面
/// 与 iPhone 全屏提醒一致的核心信息：目的地 + 距离 + 震动状态 + 一键关闭
struct WatchVerifyView: View {
    @EnvironmentObject private var receiver: WatchReceiver
    @State private var showAlert: Bool = {
        let args = CommandLine.arguments
        return !args.contains("-standby")
    }()
    @State private var distance: Double = 1.0

    var body: some View {
        ZStack {
            LinearGradient(colors: [Color.hex("3A1E0A"), Color.hex("140F0A")],
                           startPoint: .top, endPoint: .bottom)
                .ignoresSafeArea()

            if showAlert {
                alertView
            } else {
                standbyView
            }
        }
        .onAppear { receiver.playHaptic() }
    }

    // MARK: 到站提醒态
    private var alertView: some View {
        VStack(spacing: 6) {
            HStack(spacing: 6) {
                if let uiImage = UIImage(contentsOfFile: Bundle.main.path(forResource: "mascot_alert", ofType: "jpg") ?? "") {
                    Image(uiImage: uiImage)
                        .resizable().scaledToFill()
                        .frame(width: 32, height: 32)
                        .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
                } else {
                    Image(systemName: "dog.circle.fill").foregroundStyle(.orange)
                }
                Text("小柴叫你下车")
                    .font(.system(size: 12, weight: .bold))
                    .foregroundStyle(.orange)
                Spacer()
            }

            Spacer(minLength: 2)

            HStack(spacing: 4) {
                Image(systemName: "house.fill").foregroundStyle(.orange)
                Text("家").font(.system(size: 16, weight: .bold)).foregroundStyle(.white)
                Spacer()
            }

            HStack(alignment: .firstTextBaseline, spacing: 2) {
                Text(String(format: "%.1f", distance))
                    .font(.system(size: 44, weight: .bold, design: .rounded))
                    .foregroundStyle(.white)
                    .minimumScaleFactor(0.6).lineLimit(1)
                Text("km")
                    .font(.system(size: 16, weight: .semibold, design: .rounded))
                    .foregroundStyle(.orange)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            Text("距离目的地")
                .font(.system(size: 10))
                .foregroundStyle(.white.opacity(0.55))
                .frame(maxWidth: .infinity, alignment: .leading)

            Spacer(minLength: 2)

            HStack(spacing: 5) {
                Image(systemName: "waveform.path.ecg").symbolEffect(.pulse)
                Text("持续震动中").font(.system(size: 11, weight: .bold))
                Spacer()
                Text("震动").font(.system(size: 9, weight: .bold))
                    .padding(.horizontal, 6).padding(.vertical, 2)
                    .background(.black.opacity(0.2))
                    .clipShape(Capsule())
            }
            .foregroundStyle(.black)
            .padding(.horizontal, 10).padding(.vertical, 8)
            .background(LinearGradient(colors: [.orange, .orange.opacity(0.75)],
                                       startPoint: .leading, endPoint: .trailing))
            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))

            Button {
                receiver.playHaptic()
                withAnimation { showAlert = false }
            } label: {
                HStack(spacing: 5) {
                    Image(systemName: "checkmark.circle.fill")
                    Text("知道了")
                }
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(.white)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 9)
                .background(Color.white.opacity(0.12))
                .clipShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
    }

    // MARK: 守护中待机态
    private var standbyView: some View {
        VStack(spacing: 8) {
            if let uiImage = UIImage(contentsOfFile: Bundle.main.path(forResource: "mascot_sleeping", ofType: "jpg") ?? "") {
                Image(uiImage: uiImage)
                    .resizable().scaledToFill()
                    .frame(width: 64, height: 64)
                    .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
            }
            Text("小柴在打盹").font(.system(size: 14, weight: .bold)).foregroundStyle(.white)
            Text("替你盯着距离").font(.system(size: 11)).foregroundStyle(.white.opacity(0.6))

            Button {
                withAnimation { showAlert = true; receiver.playHaptic() }
            } label: {
                Text("预览到站提醒")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.orange)
                    .padding(.horizontal, 12).padding(.vertical, 7)
                    .background(Color.orange.opacity(0.15))
                    .clipShape(Capsule())
            }
            .buttonStyle(.plain)

            Button { receiver.playHaptic() } label: {
                HStack(spacing: 4) {
                    Image(systemName: "waveform.path.ecg")
                    Text("震动自检 · \(receiver.hapticCount)")
                }
                .font(.system(size: 10))
                .foregroundStyle(.white.opacity(0.5))
            }
            .buttonStyle(.plain)
        }
    }
}

// Watch 版颜色工具
extension Color {
    static func hex(_ string: String) -> Color {
        var hex = string
        if hex.hasPrefix("#") { hex.removeFirst() }
        guard let value = UInt32(hex, radix: 16) else { return .orange }
        return Color(red: Double((value >> 16) & 0xFF) / 255,
                     green: Double((value >> 8) & 0xFF) / 255,
                     blue: Double(value & 0xFF) / 255)
    }
}
