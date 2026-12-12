import SwiftUI
import MapKit

/// 地址搜索联想：包装 MKLocalSearchCompleter。
///
/// 为什么用 MapKit 原生：不需要 API key、不额外花钱，且本 App 已经在用 MapKit。
/// 用户流程与主流 App 一致：输入关键词 → 联想列表 → 点选 → 解析精确坐标 → 落 pin。
@MainActor
final class LocationSearch: ObservableObject {
    @Published var query: String = DebugFlags.searchQuery {
        didSet { completer.queryFragment = query }
    }
    @Published private(set) var completions: [MKLocalSearchCompletion] = []
    /// 点选落点动画期间为 true，供地图回调判断是否忽略这一次 center 变化
    var isResolving = false

    private let completer = MKLocalSearchCompleter()
    private let bridge = CompleterBridge()

    init() {
        // address + pointOfInterest：既搜门牌地址，也搜「望江路站」「某某公司」这类地点
        completer.resultTypes = [.address, .pointOfInterest]
        completer.delegate = bridge
        bridge.onUpdate = { [weak self] results in
            Task { @MainActor in
                // 限制条数，避免长列表把地图卡片撑爆
                self?.completions = Array(results.prefix(8))
            }
        }
    }

    /// 点选联想结果 → 解析成精确坐标与地址
    func resolve(_ completion: MKLocalSearchCompletion) async -> CLPlacemark? {
        let request = MKLocalSearch.Request(completion: completion)
        let search = MKLocalSearch(request: request)
        guard let response = try? await search.start() else { return nil }
        return response.mapItems.first?.placemark
    }
}

/// MKLocalSearchCompleter 的 delegate 是 NSObject 回调，单独拆出来避免 @MainActor 隔离冲突。
private final class CompleterBridge: NSObject, MKLocalSearchCompleterDelegate {
    var onUpdate: (([MKLocalSearchCompletion]) -> Void)?

    func completerDidUpdateResults(_ completer: MKLocalSearchCompleter) {
        onUpdate?(completer.results)
    }

    func completer(_ completer: MKLocalSearchCompleter, didFailWithError error: Error) {
        onUpdate?([])
    }
}
