import SwiftUI

/// 逐小时表格式预报：温度折线/散点 + 多行色块（空气/紫外线/风力/阵风），
/// 行可开关（存本地），点选一小时显示与昨天同小时温差。
struct HourlyTableCard: View {
    let response: WeatherResponse
    var onSelect: (HourlyWeather) -> Void = { _ in }

    @AppStorage("hourlyRowAir") private var showAir = true
    @AppStorage("hourlyRowUV") private var showUV = true
    @AppStorage("hourlyRowWind") private var showWind = true
    @AppStorage("hourlyRowGust") private var showGust = true
    @AppStorage("hourlyScatter") private var scatter = false
    @State private var selectedIndex: Int?

    private var hours: [HourlyWeather] { Array((response.hourly ?? []).prefix(24)) }

    var body: some View {
        GlassCard {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    CardTitle(text: "逐小时预报表", systemImage: "tablecells.fill")
                    Spacer()
                    Menu {
                        Toggle("空气质量行", isOn: $showAir)
                        Toggle("紫外线行", isOn: $showUV)
                        Toggle("风力行", isOn: $showWind)
                        Toggle("阵风行", isOn: $showGust)
                        Divider()
                        Toggle("散点图", isOn: $scatter)
                    } label: {
                        Image(systemName: "slider.horizontal.3")
                            .foregroundStyle(.white.opacity(0.9))
                    }
                    .accessibilityLabel("表格设置")
                }

                if let i = selectedIndex, hours.indices.contains(i) {
                    selectedLine(hour: hours[i])
                } else {
                    Text("点一列看详情和比昨天温差")
                        .font(.caption).foregroundStyle(.white.opacity(0.65))
                }

                ScrollView(.horizontal) {
                    VStack(alignment: .leading, spacing: 6) {
                        // 时间 + 图标 + 温度
                        HStack(spacing: 0) {
                            ForEach(hours.indices, id: \.self) { i in
                                columnHeader(hour: hours[i], index: i)
                            }
                        }
                        // 温度折线/散点
                        tempChart
                            .frame(width: CGFloat(hours.count) * 52, height: 84)
                        if showAir { colorRow(title: "空气", values: hours.map(\.aqi), color: { aqiColor($0) }) }
                        if showUV { colorRow(title: "紫外线", values: hours.map { $0.uvIndex ?? response.daily?.first?.uvMax }, color: { uvColor($0) }) }
                        if showWind { colorRow(title: "风力", values: hours.map(\.windKmh), color: { windColor($0) }) }
                        if showGust { colorRow(title: "阵风", values: hours.map(\.windGustKmh), color: { windColor($0) }) }
                    }
                    .padding(.vertical, 2)
                }
                .scrollIndicators(.hidden)
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func selectedLine(hour: HourlyWeather) -> some View {
        let yesterdayTemp = response.yesterdayHourly?
            .first { abs($0.time - (hour.time - 86400)) < 1800 }?.temp
        return HStack(spacing: 8) {
            Text("\(WeatherFormat.hourLabel(unixTime: hour.time, utcOffsetSeconds: response.utcOffsetSeconds)) \(hour.condition ?? "") \(WeatherFormat.temp(hour.temp))")
                .font(.subheadline.weight(.semibold)).foregroundStyle(.white)
            if let yesterdayTemp, let temp = hour.temp {
                let diff = temp - yesterdayTemp
                Text(diff >= 0
                     ? "比昨天同小时高 \(Int(diff.rounded()))°"
                     : "比昨天同小时低 \(Int(abs(diff).rounded()))°")
                    .font(.caption.weight(.semibold))
                    .padding(.horizontal, 8).padding(.vertical, 3)
                    .background((diff >= 0 ? Color.orange : Color.cyan).opacity(0.35), in: Capsule())
                    .foregroundStyle(.white)
            }
            Spacer()
            Button("各源明细") { onSelect(hour) }
                .font(.caption.weight(.semibold))
                .foregroundStyle(.cyan)
        }
    }

    private func columnHeader(hour: HourlyWeather, index: Int) -> some View {
        let night = WeatherStyle.isNight(unixTime: hour.time, response: response)
        return Button {
            Haptics.tap()
            selectedIndex = selectedIndex == index ? nil : index
        } label: {
            VStack(spacing: 5) {
                Text(index == 0 ? "现在" : WeatherFormat.hourLabel(unixTime: hour.time, utcOffsetSeconds: response.utcOffsetSeconds))
                    .font(.caption.weight(index == 0 ? .bold : .medium))
                    .foregroundStyle(.white.opacity(index == 0 ? 1 : 0.85))
                Image(systemName: WeatherStyle.symbolName(condition: hour.condition, isNight: night))
                    .foregroundStyle(WeatherStyle.symbolColor(condition: hour.condition, isNight: night))
                    .frame(height: 22)
                Text(WeatherFormat.temp(hour.temp))
                    .font(.subheadline.weight(.semibold).monospacedDigit()).foregroundStyle(.white)
            }
            .frame(width: 52)
            .padding(.vertical, 6)
            .background(selectedIndex == index ? Color.white.opacity(0.20) : Color.clear,
                        in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private var tempChart: some View {
        GeometryReader { geo in
            let temps = hours.compactMap(\.temp)
            let lo = (temps.min() ?? 0) - 1.5
            let hi = (temps.max() ?? 1) + 1.5
            let h = geo.size.height
            ZStack {
                if !scatter {
                    Path { path in
                        var started = false
                        for (i, hour) in hours.enumerated() {
                            guard let v = hour.temp else { continue }
                            let p = chartPoint(i, v, lo: lo, hi: hi, height: h)
                            if started { path.addLine(to: p) } else { path.move(to: p); started = true }
                        }
                    }
                    .stroke(LinearGradient(colors: [.cyan, .yellow, .orange],
                                           startPoint: .leading, endPoint: .trailing),
                            style: StrokeStyle(lineWidth: 2.5, lineCap: .round))
                }
                ForEach(hours.indices, id: \.self) { i in
                    if let v = hours[i].temp {
                        let p = chartPoint(i, v, lo: lo, hi: hi, height: h)
                        Circle()
                            .fill(selectedIndex == i ? Color.yellow : Color.white)
                            .frame(width: scatter ? 9 : 5, height: scatter ? 9 : 5)
                            .position(p)
                    }
                }
            }
        }
    }

    private func chartPoint(_ i: Int, _ v: Double, lo: Double, hi: Double, height: CGFloat) -> CGPoint {
        CGPoint(x: CGFloat(i) * 52 + 26,
                y: height - CGFloat((v - lo) / max(hi - lo, 0.1)) * (height - 26) - 14)
    }

    private func colorRow(title: String, values: [Double?], color: (Double) -> Color) -> some View {
        HStack(spacing: 0) {
            ForEach(values.indices, id: \.self) { i in
                VStack(spacing: 2) {
                    if i == 0 {
                        Text(title).font(.caption2.weight(.semibold)).foregroundStyle(.white.opacity(0.8))
                    } else {
                        Text(" ").font(.caption2)
                    }
                    Text(values[i].map { "\(Int($0.rounded()))" } ?? "--")
                        .font(.caption2.weight(.semibold).monospacedDigit())
                        .foregroundStyle(.white)
                        .frame(width: 44, height: 20)
                        .background(values[i].map { color($0).opacity(0.55) } ?? Color.white.opacity(0.10),
                                    in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                }
                .frame(width: 52)
            }
        }
    }

    private func aqiColor(_ v: Double) -> Color {
        switch v {
        case ..<51: return .green
        case ..<101: return .yellow
        case ..<151: return .orange
        default: return .red
        }
    }

    private func uvColor(_ v: Double) -> Color {
        switch v {
        case ..<3: return .green
        case ..<6: return .yellow
        case ..<8: return .orange
        default: return .red
        }
    }

    private func windColor(_ v: Double) -> Color {
        switch v {
        case ..<12: return .cyan
        case ..<29: return .blue
        case ..<50: return .orange
        default: return .red
        }
    }
}
