import SwiftUI

struct WatchAlarmView: View {
    @EnvironmentObject private var receiver: WatchReceiver

    var body: some View {
        ZStack {
            // ⚠️ 之前写死 `3A1E0A`（自己定义的 Color.hex），
            // 和 App 的主题渐变不是一套色。
            //
            // ⚠️ **但也不能直接用琥珀色叠**：琥珀 (`#FF8A3D`) 在深色底上
            // 混出来的中间色是**浑浊的棕**（实测截图），看着脏、廉价。
            //
            // 正确做法：**深棕底 + 顶部一层很淡的琥珀光晕** ——
            // 保留"暖色"的品牌感，但不让琥珀主导整个底色。
            ZStack {
                // 底：**中性深色**（与 App 深色模式的卡片底 `#1C222B` 同一家族），
                // 不是棕色 —— 棕色底 + 琥珀光晕叠出来是脏褐色（实测截图）。
                LinearGradient(colors: [Color(red: 0.11, green: 0.13, blue: 0.17),
                                        Color(red: 0.05, green: 0.06, blue: 0.08)],
                               startPoint: .top, endPoint: .bottom)
                // 顶部琥珀光晕：**很淡**（0.18），只是让画面"暖"一点，
                // 不参与主色 —— 主色仍然是中性深色。
                RadialGradient(colors: [ThemeColors.accentDeepDark.opacity(0.18),
                                         .clear],
                               center: .top, startRadius: 10, endRadius: 240)
            }
            .ignoresSafeArea()
            if receiver.showAlert { alertView } else if receiver.hasTrip { tripView } else { standbyView }
        }
    }

    private var alertView: some View {
        VStack(spacing: 6) {
            HStack(spacing: 6) {
                // 关怀模式：无柴犬插画，只留文字
                if !receiver.careMode,
                   let img = UIImage(contentsOfFile: Bundle.main.path(forResource: "mascot_A6", ofType: "jpg") ?? "") {
                    Image(uiImage: img).resizable().scaledToFill()
                        .frame(width: 32, height: 32)
                        .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
                }
                Text("watch.title")
                    .font(.system(size: receiver.careMode ? 17 : 12, weight: .bold))
                    .foregroundStyle(ThemeColors.accentDark)
                Spacer()
            }
            Spacer(minLength: 2)
            HStack(spacing: 4) {
                Image(systemName: "house.fill").foregroundStyle(ThemeColors.accentDark)
                Text(receiver.destinationName.isEmpty ? "home.title" : receiver.destinationName)
                    .font(.system(size: receiver.careMode ? 20 : 16, weight: .bold))
                    .foregroundStyle(.white)
                    .lineLimit(1).minimumScaleFactor(0.7)
                Spacer()
            }
            HStack(alignment: .firstTextBaseline, spacing: 2) {
                Text(String(format: "%.1f", receiver.distanceKm))
                    .font(.system(size: receiver.careMode ? 54 : 44, weight: .bold, design: .rounded))
                    .foregroundStyle(.white)
                    .minimumScaleFactor(0.6).lineLimit(1)
                Text("km").font(.system(size: 16, weight: .semibold, design: .rounded))
                    .foregroundStyle(ThemeColors.accentDark)
            }.frame(maxWidth: .infinity, alignment: .leading)
            Text("watch.distanceTo").font(.system(size: 10))
                .foregroundStyle(.white.opacity(0.55)).frame(maxWidth: .infinity, alignment: .leading)
            Spacer(minLength: 2)
            HStack(spacing: 5) {
                Image(systemName: "waveform.path.ecg").symbolEffect(.pulse)
                Text("watch.vibrating").font(.system(size: 11, weight: .bold))
                Spacer()
            }
            .foregroundStyle(.black).padding(.horizontal, 10).padding(.vertical, 8)
            .background(LinearGradient(colors: [ThemeColors.accentDark, ThemeColors.accentDark.opacity(0.75)],
                                       startPoint: .leading, endPoint: .trailing))
            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            Button {
                // 本地先停震动 + 关页 + 清自动停止计时器，不等手机回执 ——
                // 否则按下后还会震一下。
                receiver.acknowledge()   // 内部已 stopAlert() + 回执给 iPhone
            } label: {
                HStack(spacing: 5) {
                    Image(systemName: "checkmark.circle.fill")
                    Text("watch.gotIt")
                }
                .font(.system(size: receiver.careMode ? 16 : 12, weight: .semibold))
                .foregroundStyle(.white)
                .frame(maxWidth: .infinity).padding(.vertical, receiver.careMode ? 14 : 9)
                .background(Color.white.opacity(0.12))
                .clipShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
            }.buttonStyle(.plain)
        }
        .padding(.horizontal, 14).padding(.vertical, 10)
    }

    /// 行程屏（有行程时显示实时距离）
    ///
    /// 之前只有「Hachi在打盹」占位屏，用户不知道还有多远。
    /// 现在 iPhone 每 30 秒同步一次行程状态（applicationContext），
    /// 手表显示实时距离 —— 抬腕一眼就知道「还有多远、该出发了没」。
    private var tripView: some View {
        // 2026-12-02：真机（Series 7）反馈内容缩在左半屏、字太小。
        // 原版 VStack 没有 frame(maxWidth:) —— 里面那些 .frame(maxWidth: .infinity,
        // alignment: .leading) 是相对 VStack 的**内容宽度**，不是屏幕宽度，
        // 所以整体贴左、右边空一大片。现在撑满屏幕 + 内容居中，元素整体放大一档。
        VStack(spacing: 12) {
            Spacer(minLength: 0)

            VStack(spacing: 8) {
                if !receiver.careMode,
                   let img = UIImage(contentsOfFile: Bundle.main.path(forResource: "mascot_A7", ofType: "jpg") ?? "") {
                    Image(uiImage: img).resizable().scaledToFit()
                        .frame(width: 56, height: 56)
                        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                }
                Text(receiver.destinationName.isEmpty ? "home.title" : receiver.destinationName)
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.9))
                    .lineLimit(1).minimumScaleFactor(0.8)
            }

            HStack(alignment: .firstTextBaseline, spacing: 3) {
                Text(String(format: "%.1f", receiver.distanceKm))
                    .font(.system(size: 58, weight: .bold, design: .rounded))
                    .foregroundStyle(.white)
                    .minimumScaleFactor(0.5).lineLimit(1)
                    .contentTransition(.numericText())
                Text("km").font(.system(size: 18, weight: .semibold, design: .rounded))
                    .foregroundStyle(ThemeColors.accentDark)
            }

            HStack(spacing: 6) {
                Image(systemName: "figure.walk").font(.system(size: 14, weight: .semibold))
                Text(receiver.tripPhase.isEmpty ? "watch.standby.sub" : receiver.tripPhase)
                    .font(.system(size: 14, weight: .medium))
                    // 状态文案来自 iPhone（已本地化），四语长度差异大：
                    // 英文 "With you all the way" 比中文 "陪伴中" 长好几倍。
                    // 放大字号后必须允许收缩，否则小屏上会截断。
                    .lineLimit(1).minimumScaleFactor(0.7)
            }
            .foregroundStyle(ThemeColors.accentDark.opacity(0.9))

            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(.horizontal, 14).padding(.vertical, 8)
    }

    /// 待机屏（没有行程信息时）
    private var standbyView: some View {
        // 2026-12-01：真机（Series 7 / 45mm）上图标和字都偏小，
        // 略微放大：柴犬 64→76、标题 14→16、副标题 11→13。
        // 只动待机屏，提醒屏和行程屏信息密度高，不跟着放大。
        VStack(spacing: 10) {
            // ⚠️ A1「待命中·安静守望」——
            // 之前这里用的是 mascot_sleeping（趴卧闭眼的旧素材），
            // 与「Hachi在打盹」的文案配套；而文案已改成「陪你到站」，
            // 素材却还是趴着睡觉的，图文不符。
            if let img = UIImage(contentsOfFile: Bundle.main.path(forResource: "mascot_A1", ofType: "jpg") ?? "") {
                Image(uiImage: img).resizable().scaledToFill()
                    .frame(width: 76, height: 76)
                    .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
            }
            Text("watch.standby").font(.system(size: 16, weight: .bold)).foregroundStyle(.white)
            Text("watch.standby.sub").font(.system(size: 13)).foregroundStyle(.white.opacity(0.6))
        }
    }
}
