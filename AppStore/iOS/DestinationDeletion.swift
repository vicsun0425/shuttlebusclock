import SwiftUI
import SwiftData

/// 删除目的地的统一收尾
///
/// 不能只做 `context.delete()`：如果这个目的地正在响铃 / 弹着全屏页，
/// 直接删数据会留下「闹铃还在响、锁屏卡片还在、手表还显示距离」的幽灵状态。
/// 围栏和兜底通知由 ContentView 的 `@Query onChange` → reschedule 全量重排，
/// 这里只负责「立刻停掉这一条正在进行的提醒」+ 删数据。
@MainActor
enum DestinationDeletion {
    static func remove(_ dest: Destination, context: ModelContext) {
        let id = dest.id
        // 只有正在提醒的才是这个目的地，才走统一收尾；
        // 否则会误停另一个目的地的持续闹铃。
        if NotificationService.shared.activeAlert?.destinationID == id {
            TripCoordinator.shared.acknowledgeArrival(destinationID: id)
        }
        FallbackScheduler.shared.cancelFallback(for: id)
        // ⚠️ 门闩是按目的地 id 落盘的，不清就会永久残留在 UserDefaults 里。
        // id 是 UUID 不会撞，但键会无限堆积；而且用户「删掉重建同名目的地」
        // 时会继承旧门闩，导致新目的地莫名其妙不响。
        AlertLatchStore.forget(id)
        context.delete(dest)
        try? context.save()
    }
}

/// 自定义左滑删除（iOS 17+ 全版本可用）
///
/// SwiftUI 原生 `.swipeActions` 只在 List 里生效，而 `.swipeActionsContainer`
/// 要到 iOS 27 才有 —— 首页是自定义卡片 + ScrollView，只能自己实现。
/// 用 simultaneousGesture 而不是 gesture：垂直滚动优先交给 ScrollView，
/// 只有水平位移明显大于垂直位移时才接管，避免左滑把整个页面卡住。
struct SwipeToDeleteRow<Content: View>: View {
    private let revealWidth: CGFloat = 88
    @State private var offset: CGFloat = 0
    @State private var revealed = false
    @ViewBuilder private var content: Content
    private let onDelete: () -> Void

    init(onDelete: @escaping () -> Void,
         @ViewBuilder content: () -> Content) {
        self.onDelete = onDelete
        self.content = content()
    }

    var body: some View {
        ZStack(alignment: .trailing) {
            // 底层：红色删除按钮，卡片左滑后露出来
            Button {
                close()
                onDelete()
            } label: {
                Image(systemName: "trash")
                    .font(.system(size: 21, weight: .bold))
                    .foregroundStyle(.white)
                    .frame(width: revealWidth, height: 60)
            }
            .buttonStyle(.plain)
            .background(Color.red)
            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))

            content
                .offset(x: offset)
                // 遮罩必须跟着卡片一起位移：放在 ZStack 顶层会盖住右侧露出的
                // 删除按钮，用户点了没反应。
                .overlay {
                    if revealed {
                        Color.clear
                            .contentShape(Rectangle())
                            .onTapGesture { close() }
                    }
                }
                .simultaneousGesture(
                    DragGesture(minimumDistance: 22, coordinateSpace: .local)
                        .onChanged { value in
                            let dx = value.translation.width
                            let dy = value.translation.height
                            // 水平位移不占主导就不接管，让 ScrollView 正常上下滚
                            guard abs(dx) > abs(dy) else { return }
                            let base: CGFloat = revealed ? -revealWidth : 0
                            offset = max(-revealWidth, min(0, base + dx))
                        }
                        .onEnded { _ in
                            withAnimation(.spring(response: 0.25, dampingFraction: 0.85)) {
                                if offset < -40 {
                                    offset = -revealWidth
                                    revealed = true
                                } else {
                                    offset = 0
                                    revealed = false
                                }
                            }
                        }
                )
        }
        // 不加 .clipped()：首页卡片自带阴影，裁切会把阴影切掉、视觉变平。
        // 卡片左移超出屏幕的部分本来就在屏幕外，系统自然会裁掉。
    }

    private func close() {
        withAnimation(.spring(response: 0.25, dampingFraction: 0.85)) {
            offset = 0
            revealed = false
        }
    }
}
