import SwiftUI

/// 玻璃拟态卡片：半透明填充 + 细描边。
/// 不用 ultraThinMaterial——几十张卡叠在动态背景上，毛玻璃每帧都要重模糊背景，
/// 是滑动卡顿的头号来源；半透明色视觉接近，滚动时只是图层平移。
struct GlassCard<Content: View>: View {
    var cornerRadius: CGFloat
    let content: Content

    init(cornerRadius: CGFloat = 20, @ViewBuilder content: () -> Content) {
        self.cornerRadius = cornerRadius
        self.content = content()
    }

    var body: some View {
        content
            .background {
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .fill(LinearGradient(
                        colors: [Color.white.opacity(0.16), Color.white.opacity(0.08)],
                        startPoint: .top, endPoint: .bottom))
                    .overlay {
                        RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                            .strokeBorder(
                                LinearGradient(
                                    colors: [Color.white.opacity(0.32),
                                             Color.white.opacity(0.10)],
                                    startPoint: .top, endPoint: .bottom),
                                lineWidth: 0.5)
                    }
            }
    }
}

/// 卡片小标题，如「逐小时预报」。
struct CardTitle: View {
    let text: String
    let systemImage: String

    var body: some View {
        Label(text, systemImage: systemImage)
            .font(.footnote.weight(.semibold))
            .foregroundStyle(.white.opacity(0.75))
            .textCase(.uppercase)
    }
}

/// 投票拆分：每种天气几票，横条按最高票数缩放。票数相同时按名称排序，保证稳定。
struct VoteDetailView: View {
    let voteDetail: [String: Int]?
    let votes: String?

    private struct Entry: Identifiable {
        var condition: String
        var count: Int
        var id: String { condition }
    }

    private var entries: [Entry] {
        guard let voteDetail else { return [] }
        return voteDetail
            .map { Entry(condition: $0.key, count: $0.value) }
            .sorted {
                if $0.count != $1.count { return $0.count > $1.count }
                return $0.condition < $1.condition
            }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("投票拆分")
                    .font(.headline)
                Spacer()
                if let votes {
                    Text("共识 \(votes) 票")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
            }
            if entries.isEmpty {
                Text("暂无投票数据")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            } else {
                let maxCount = max(entries.map(\.count).max() ?? 1, 1)
                ForEach(entries) { entry in
                    HStack(spacing: 10) {
                        Text(entry.condition)
                            .font(.subheadline)
                            .frame(width: 56, alignment: .leading)
                        GeometryReader { proxy in
                            ZStack(alignment: .leading) {
                                Capsule()
                                    .fill(Color.secondary.opacity(0.18))
                                Capsule()
                                    .fill(Color.accentColor)
                                    .frame(width: proxy.size.width * CGFloat(entry.count) / CGFloat(maxCount))
                                    .animation(.spring(response: 0.7, dampingFraction: 0.85), value: entry.count)
                            }
                        }
                        .frame(height: 8)
                        Text("\(entry.count) 票")
                            .font(.subheadline.monospacedDigit())
                            .foregroundStyle(.secondary)
                            .frame(width: 44, alignment: .trailing)
                    }
                }
            }
        }
    }
}

/// 各源明细一行（逐小时 / 当前）：源名、天气、温度、降雨概率。
/// 顺序由服务端排好（国内源在前），这里不重排。
struct SourceCurrentRow: View {
    let source: SourceCurrent
    var isNight: Bool = false

    static func observedText(_ epoch: Double) -> String {
        let f = DateFormatter()
        f.dateFormat = "HH:mm"
        return f.string(from: Date(timeIntervalSince1970: epoch))
    }

    var body: some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 1) {
                Text(SourceLabel.displayName(source.source))
                    .font(.subheadline.weight(.medium))
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
                // 站实况滞后约半小时以上，标观测时间不冒充当前
                if let observedAt = source.observedAt {
                    Text("\(Self.observedText(observedAt)) 观测")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            }
            .frame(width: 118, alignment: .leading)
            Image(systemName: WeatherStyle.symbolName(condition: source.condition, isNight: isNight))
                .foregroundStyle(WeatherStyle.symbolColor(condition: source.condition, isNight: isNight))
                .frame(width: 24)
            Text(source.condition ?? "--")
                .font(.subheadline)
            Spacer()
            Text(WeatherFormat.temp(source.temp))
                .font(.subheadline.monospacedDigit())
                .frame(width: 48, alignment: .trailing)
            HStack(spacing: 2) {
                Image(systemName: "drop.fill")
                    .font(.caption2)
                Text(WeatherFormat.percent(source.rainProb))
                    .font(.subheadline.monospacedDigit())
            }
            .foregroundStyle(.blue)
            .frame(width: 64, alignment: .trailing)
        }
        .padding(.vertical, 4)
    }
}

/// 各源明细一行（逐日）：源名、天气、最高 / 最低、降雨概率。
struct SourceDailyRow: View {
    let source: SourceDaily

    var body: some View {
        HStack(spacing: 10) {
            Text(SourceLabel.displayName(source.source))
                .font(.subheadline.weight(.medium))
                .lineLimit(1)
                .minimumScaleFactor(0.75)
                .frame(width: 118, alignment: .leading)
            Image(systemName: WeatherStyle.symbolName(condition: source.condition, isNight: false))
                .foregroundStyle(WeatherStyle.symbolColor(condition: source.condition, isNight: false))
                .frame(width: 24)
            Text(source.condition ?? "--")
                .font(.subheadline)
            Spacer()
            Text("\(WeatherFormat.tempValue(source.tmin))° / \(WeatherFormat.tempValue(source.tmax))°")
                .font(.subheadline.monospacedDigit())
            HStack(spacing: 2) {
                Image(systemName: "drop.fill")
                    .font(.caption2)
                Text(WeatherFormat.percent(source.rainProb))
                    .font(.subheadline.monospacedDigit())
            }
            .foregroundStyle(.blue)
            .frame(width: 64, alignment: .trailing)
        }
        .padding(.vertical, 4)
    }
}
