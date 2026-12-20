import SwiftUI

/// 置信度：预报不是实况，多家越一致越可信。本地算，零新增调用。
///
/// 三个分项（缺数据时剔除该项、权重重新归一）：
/// - 状况一致率（权重 45%）：得票最高天气占总票数比例
/// - 温度离散度（权重 35%）：各源温度标准差，0° 满分，≥4° 零分，线性
/// - 降雨分歧（权重 20%）：各源降雨概率标准差，0 满分，≥40 个百分点零分，线性
/// 再乘时效衰减：逐小时每小时 -0.25%（封顶 -18%），逐日每天 -4%，当前不衰减。
/// 结果夹在 30%–99%。≥85 高，≥65 中，其余低。
struct Confidence {
    var percent: Int
    var conditionScore: Double?
    var tempScore: Double?
    var rainScore: Double?
    var tempSpread: Double?
    var topCondition: String?
    var topVotes: Int
    var totalVotes: Int
    var horizonNote: String

    var level: String {
        if percent >= 85 { return "高" }
        if percent >= 65 { return "中" }
        return "低"
    }

    var color: Color {
        if percent >= 85 { return Color(red: 0.35, green: 0.90, blue: 0.55) }
        if percent >= 65 { return Color(red: 1.0, green: 0.85, blue: 0.35) }
        return Color(red: 1.0, green: 0.55, blue: 0.35)
    }

    var explanationLines: [String] {
        var lines: [String] = []
        if let topCondition, totalVotes > 0 {
            lines.append("状况一致：\(totalVotes) 家里 \(topVotes) 家报「\(topCondition)」")
        }
        if let tempSpread {
            lines.append(String(format: "温度分歧：各源温度标准差 %.1f°，越小越可信", tempSpread))
        }
        if let rainScore {
            lines.append("降雨分歧得分 \(Int((rainScore * 100).rounded())) 分（各源降雨概率越接近分越高）")
        }
        lines.append(horizonNote)
        lines.append("算法：状况一致 45% + 温度离散 35% + 降雨分歧 20%，再乘时效衰减。")
        return lines
    }
}

enum ConfidenceCalc {

    static func current(_ cur: CurrentWeather?) -> Confidence? {
        guard let cur else { return nil }
        let temps: [Double] = (cur.sources ?? []).compactMap { $0.temp }
        let rains: [Double] = (cur.sources ?? []).compactMap { $0.rainProb }
        return make(voteDetail: cur.voteDetail, temps: temps, rains: rains,
                    decay: 1.0, horizonNote: "当前状况不做时效衰减。")
    }

    static func hourly(_ hour: HourlyWeather, index: Int) -> Confidence? {
        let temps: [Double] = (hour.sources ?? []).compactMap { $0.temp }
        let rains: [Double] = (hour.sources ?? []).compactMap { $0.rainProb }
        let decay = 1.0 - min(Double(index) * 0.0025, 0.18)
        let note = index <= 1
            ? "临近时段，时效衰减很小。"
            : "预报时效约 \(index) 小时，越远越不确定，已做衰减。"
        return make(voteDetail: hour.voteDetail, temps: temps, rains: rains,
                    decay: decay, horizonNote: note)
    }

    static func daily(_ day: DailyWeather, index: Int) -> Confidence? {
        let sources = day.sources ?? []
        let tmaxes: [Double] = sources.compactMap { $0.tmax }
        let tmins: [Double] = sources.compactMap { $0.tmin }
        let rains: [Double] = sources.compactMap { $0.rainProb }
        // 逐日温度离散取最高/最低标准差的平均，折成等效温度样本传给 make
        let spread = averageSpread(tmaxes, tmins)
        let decay = 1.0 - Double(index) * 0.04
        let note = index == 0
            ? "今天的预报，时效衰减最小。"
            : "提前 \(index) 天的预报，已做时效衰减。"
        return make(voteDetail: day.voteDetail, temps: [],
                    rains: rains, decay: decay, horizonNote: note,
                    tempSpreadOverride: spread)
    }

    // MARK: - 内部

    private static func make(voteDetail: [String: Int]?,
                             temps: [Double],
                             rains: [Double],
                             decay: Double,
                             horizonNote: String,
                             tempSpreadOverride: Double? = nil) -> Confidence? {
        let detail = voteDetail ?? [:]
        let total = detail.values.reduce(0, +)
        let top = detail.max { $0.value < $1.value }
        var conditionScore: Double?
        if total > 0, let top {
            conditionScore = Double(top.value) / Double(total)
        }

        let spread = tempSpreadOverride ?? standardDeviation(temps)
        var tempScore: Double?
        if let spread {
            tempScore = clamp01(1.0 - spread / 4.0)
        }

        var rainScore: Double?
        if let rainSpread = standardDeviation(rains) {
            rainScore = clamp01(1.0 - rainSpread / 40.0)
        }

        var weighted = 0.0
        var weightSum = 0.0
        if let conditionScore { weighted += conditionScore * 0.45; weightSum += 0.45 }
        if let tempScore { weighted += tempScore * 0.35; weightSum += 0.35 }
        if let rainScore { weighted += rainScore * 0.20; weightSum += 0.20 }
        guard weightSum > 0 else { return nil }

        let raw = weighted / weightSum * decay
        let percent = Int(min(max(raw * 100, 30), 99).rounded())
        return Confidence(percent: percent,
                          conditionScore: conditionScore,
                          tempScore: tempScore,
                          rainScore: rainScore,
                          tempSpread: spread,
                          topCondition: top?.key,
                          topVotes: top?.value ?? 0,
                          totalVotes: total,
                          horizonNote: horizonNote)
    }

    private static func standardDeviation(_ values: [Double]) -> Double? {
        guard values.count >= 2 else { return nil }
        let mean = values.reduce(0, +) / Double(values.count)
        var sum = 0.0
        for v in values { sum += (v - mean) * (v - mean) }
        return (sum / Double(values.count)).squareRoot()
    }

    private static func averageSpread(_ a: [Double], _ b: [Double]) -> Double? {
        let sa = standardDeviation(a)
        let sb = standardDeviation(b)
        if let sa, let sb { return (sa + sb) / 2 }
        return sa ?? sb
    }

    private static func clamp01(_ v: Double) -> Double {
        min(max(v, 0), 1)
    }
}

/// 主界面小标签：「置信度 92%」
struct ConfidenceTag: View {
    let confidence: Confidence

    var body: some View {
        HStack(spacing: 4) {
            Image(systemName: "checkmark.seal.fill")
                .font(.caption2)
            Text("置信度 \(confidence.percent)%")
                .font(.footnote.weight(.semibold).monospacedDigit())
        }
        .foregroundStyle(Color.white)
        .padding(.horizontal, 10)
        .padding(.vertical, 4)
        .background(confidence.color.opacity(0.40), in: Capsule())
    }
}

/// 详情页里的置信度区块：大百分比 + 分项条 + 计算说明。
struct ConfidenceSectionView: View {
    let confidence: Confidence

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text("置信度")
                    .font(.headline)
                Text("\(confidence.percent)%")
                    .font(.title2.weight(.bold).monospacedDigit())
                    .foregroundStyle(confidence.color)
                Text(confidence.level)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.secondary)
                Spacer()
            }
            scoreBar(title: "状况一致", score: confidence.conditionScore)
            scoreBar(title: "温度离散", score: confidence.tempScore)
            scoreBar(title: "降雨分歧", score: confidence.rainScore)
            ForEach(confidence.explanationLines.indices, id: \.self) { i in
                Text(confidence.explanationLines[i])
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
    }

    @ViewBuilder
    private func scoreBar(title: String, score: Double?) -> some View {
        if let score {
            HStack(spacing: 10) {
                Text(title)
                    .font(.subheadline)
                    .frame(width: 64, alignment: .leading)
                GeometryReader { proxy in
                    ZStack(alignment: .leading) {
                        Capsule().fill(Color.secondary.opacity(0.18))
                        Capsule().fill(confidence.color)
                            .frame(width: proxy.size.width * CGFloat(min(max(score, 0), 1)))
                    }
                }
                .frame(height: 8)
                Text("\(Int((score * 100).rounded())) 分")
                    .font(.subheadline.monospacedDigit())
                    .foregroundStyle(.secondary)
                    .frame(width: 52, alignment: .trailing)
            }
        }
    }
}
