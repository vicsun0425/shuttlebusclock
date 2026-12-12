import SwiftUI
import AudioToolbox

/// App 内的全屏提醒页：模仿闹钟，上滑关闭 / 点按钮延后。
/// 说明：真正的「锁屏接管 + 系统级滑动关闭」iOS 不开放给第三方，
/// 用户点锁屏通知横幅后会进到这个页面。
struct FullScreenAlarmView: View {
    let alert: NotificationService.ArrivalAlert
    let onDismiss: () -> Void
    let onSnooze: () -> Void

    @State private var dragOffset: CGSize = .zero
    private let dismissThreshold: CGFloat = 120

    var body: some View {
        ZStack {
            LinearGradient(
                colors: [Color.indigo, Color.blue],
                startPoint: .top,
                endPoint: .bottom
            )
            .ignoresSafeArea()

            VStack(spacing: 24) {
                Spacer()

                Image(systemName: "bell.waveform.fill")
                    .font(.system(size: 70))
                    .foregroundStyle(.white)

                Text("快到了")
                    .font(.largeTitle.bold())
                    .foregroundStyle(.white)

                Text("距离\(alert.destinationName)约")
                    .font(.title3)
                    .foregroundStyle(.white.opacity(0.85))

                Text(String(format: "%.1f", alert.distanceKm))
                    .font(.system(size: 84, weight: .heavy, design: .rounded))
                    .foregroundStyle(.white)
                + Text(" 公里")
                    .font(.title)
                    .foregroundStyle(.white.opacity(0.85))

                Spacer()

                // 上滑关闭区域
                VStack(spacing: 12) {
                    Image(systemName: "chevron.up.chevron.up")
                        .font(.title)
                        .foregroundStyle(.white)
                        .opacity(Double(max(0, 1 - abs(dragOffset.height) / dismissThreshold)))

                    Text("上滑关闭")
                        .font(.subheadline.bold())
                        .foregroundStyle(.white.opacity(0.9))

                    RoundedRectangle(cornerRadius: 32)
                        .fill(.white.opacity(0.25))
                        .frame(width: 260, height: 64)
                        .overlay(
                            Image(systemName: "checkmark")
                                .font(.title.bold())
                                .foregroundStyle(.white)
                        )
                }
                .offset(y: dragOffset.height)
                .gesture(
                    DragGesture()
                        .onChanged { value in
                            dragOffset = value.translation
                        }
                        .onEnded { value in
                            if value.translation.height < -dismissThreshold {
                                onDismiss()
                            } else {
                                withAnimation(.spring()) { dragOffset = .zero }
                            }
                        }
                )

                Button {
                    onSnooze()
                    onDismiss()
                } label: {
                    Text("5 分钟后再提醒")
                        .font(.subheadline.bold())
                        .foregroundStyle(.white)
                        .padding(.horizontal, 24)
                        .padding(.vertical, 12)
                        .background(.white.opacity(0.15), in: Capsule())
                }
                .padding(.top, 8)

                Spacer()
            }
            .padding()
        }
        .onAppear {
            // 进入页面时再震一次，强化提醒
            AudioServicesPlaySystemSound(SystemSoundID(kSystemSoundID_Vibrate))
        }
    }
}
