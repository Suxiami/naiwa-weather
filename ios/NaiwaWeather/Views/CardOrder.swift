import SwiftUI

enum HomeCardKind: String, CaseIterable, Identifiable {
    case warnings
    case minutely
    case summary
    case hourly
    case daily
    case stations
    case air
    case indices
    case sun
    case today

    var id: String { rawValue }

    var title: String {
        switch self {
        case .warnings: return "天气预警"
        case .minutely: return "未来2小时降水"
        case .summary: return "一句话与穿衣"
        case .hourly: return "逐小时预报"
        case .daily: return "多日预报"
        case .stations: return "附近气象站"
        case .air: return "空气质量"
        case .indices: return "生活指数"
        case .sun: return "日出日落"
        case .today: return "今天明天"
        }
    }

    var systemImage: String {
        switch self {
        case .warnings: return "exclamationmark.triangle.fill"
        case .minutely: return "cloud.rain.fill"
        case .summary: return "sparkles"
        case .hourly: return "clock.fill"
        case .daily: return "calendar"
        case .stations: return "antenna.radiowaves.left.and.right"
        case .air: return "aqi.medium"
        case .indices: return "heart.text.square.fill"
        case .sun: return "sun.and.horizon.fill"
        case .today: return "thermometer.medium"
        }
    }

    static var defaultOrder: [HomeCardKind] {
        [.warnings, .minutely, .summary, .hourly, .daily,
         .stations, .air, .indices, .sun, .today]
    }

    static func loadOrder() -> [HomeCardKind] {
        let saved = (SharedStore.homeCardOrderRaws ?? [])
            .compactMap { HomeCardKind(rawValue: $0) }
        var order: [HomeCardKind] = []
        for kind in saved where !order.contains(kind) {
            order.append(kind)
        }
        for kind in defaultOrder where !order.contains(kind) {
            order.append(kind)
        }
        return order
    }

    static func loadHidden() -> Set<HomeCardKind> {
        Set((SharedStore.homeCardHiddenRaws ?? [])
            .compactMap { HomeCardKind(rawValue: $0) })
    }

    static func save(order: [HomeCardKind], hidden: Set<HomeCardKind>) {
        SharedStore.homeCardOrderRaws = order.map(\.rawValue)
        SharedStore.homeCardHiddenRaws = hidden.map(\.rawValue)
    }
}

struct CardOrderEditorView: View {
    @State private var order: [HomeCardKind] = HomeCardKind.loadOrder()
    @State private var hidden: Set<HomeCardKind> = HomeCardKind.loadHidden()

    var body: some View {
        List {
            Section {
                ForEach(order) { kind in
                    HStack(spacing: 12) {
                        Image(systemName: kind.systemImage)
                            .foregroundStyle(WTheme.green)
                            .frame(width: 26)
                        Text(kind.title)
                        Spacer()
                        Toggle("", isOn: Binding(
                            get: { !hidden.contains(kind) },
                            set: { shown in
                                if shown { hidden.remove(kind) }
                                else { hidden.insert(kind) }
                                persist()
                            }))
                            .labelsHidden()
                    }
                }
                .onMove { from, to in
                    order.move(fromOffsets: from, toOffset: to)
                    persist()
                }
            } footer: {
                Text("拖动右侧手柄调整首页卡片顺序，开关控制显隐。")
            }
        }
        .navigationTitle("首页卡片")
        .wListStyle()
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { EditButton() }
    }

    private func persist() {
        HomeCardKind.save(order: order, hidden: hidden)
    }
}
