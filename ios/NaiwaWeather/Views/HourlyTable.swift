import SwiftUI

/// 逐小时预报表（学彩云的信息组织，自有配色）：
/// 顶部日期/图标/状况，温度折线（数字标注 + 24h 前虚线 + 图例），
/// 下面空气/紫外线/风力/阵风/降雨色块行（按等级变色，可开关），底部时间轴。
/// 与下面 7 天横滑卡联动：划表高亮对应天，点天卡滚到那天的小时。
struct HourlyTableCard: View {
    let response: WeatherResponse
    /// 当前联动高亮的天（0=今天），双向绑定
    @Binding var linkedDayIndex: Int
    /// 外部请求滚到某小时下标（点天卡时设置，处理完清 nil）
    @Binding var scrollToHourRequest: Int?
    var onSelect: (HourlyWeather) -> Void = { _ in }

    @AppStorage("hourlyRowAir") private var showAir = true
    @AppStorage("hourlyRowUV") private var showUV = true
    @AppStorage("hourlyRowWind") private var showWind = true
    @AppStorage("hourlyRowGust") private var showGust = true
    @AppStorage("hourlyRowRain") private var showRain = true
    @AppStorage("hourlyRowConf") private var showConf = false
    @AppStorage("hourlyScatter") private var scatter = false
    @State private var selectedIndex: Int?
    @State private var scrolledID: Int?
    @State private var suppressLink = false

    private let colW: CGFloat = 56
    private let headerH: CGFloat = 66
    private let chartH: CGFloat = 104
    private let rowH: CGFloat = 28
    private let timeH: CGFloat = 22
    private let spacing: CGFloat = 6

    private var hours: [HourlyWeather] { Array((response.hourly ?? []).prefix(48)) }
    private var days: [DailyWeather] { Array((response.daily ?? []).prefix(7)) }

    /// 每小时属于第几天（按接口时区日期匹配 daily.date）
    private var hourDayIndices: [Int] {
        let offset = Int64(response.utcOffsetSeconds ?? TimeZone.current.secondsFromGMT())
        return hours.map { hour in
            let dayStart = (hour.time + offset) / 86400
            for (i, day) in days.enumerated() {
                if let start = dayStartUnix(day.date, offset: offset),
                   (start + offset) / 86400 == dayStart {
                    return i
                }
            }
            return 0
        }
    }

    private func dayStartUnix(_ dateString: String, offset: Int64) -> Int64? {
        let parts = dateString.split(separator: "-").compactMap { Int64($0) }
        guard parts.count == 3 else { return nil }
        // days-from-civil（Howard Hinnant 算法），避免 DateFormatter 时区坑
        var y = parts[0]
        let m = parts[1]
        let d = parts[2]
        if m <= 2 { y -= 1 }
        let era = (y >= 0 ? y : y - 399) / 400
        let yoe = y - era * 400
        let mp = (m + 9) % 12
        let doy = (153 * mp + 2) / 5 + d - 1
        let doe = yoe * 365 + yoe / 4 - yoe / 100 + doy
        let daysSinceEpoch = era * 146097 + doe - 719468
        return daysSinceEpoch * 86400 - offset
    }

    var body: some View {
        GlassCard {
            VStack(alignment: .leading, spacing: 10) {
                headerRow
                selectionLine
                tableBody
                legendRow
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .onChange(of: scrollToHourRequest) { _, request in
            guard let request, hours.indices.contains(request) else { return }
            suppressLink = true
            selectedIndex = request
            withAnimation(.easeInOut(duration: 0.45)) {
                scrolledID = request
            }
            scrollToHourRequest = nil
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) {
                suppressLink = false
            }
        }
        .onChange(of: scrolledID) { _, newID in
            guard !suppressLink, let newID else { return }
            let indices = hourDayIndices
            let probe = min(newID + 2, max(indices.count - 1, 0))
            if indices.indices.contains(probe), indices[probe] != linkedDayIndex {
                linkedDayIndex = indices[probe]
            }
        }
    }

    // MARK: - 头部

    private var headerRow: some View {
        HStack {
            CardTitle(text: "逐小时预报", systemImage: "clock.fill")
            Spacer()
            settingsMenu
        }
    }

    private var settingsMenu: some View {
        Menu {
            Toggle("空气质量行", isOn: $showAir)
            Toggle("紫外线行", isOn: $showUV)
            Toggle("风力行", isOn: $showWind)
            Toggle("阵风行", isOn: $showGust)
            Toggle("降雨概率行", isOn: $showRain)
            Toggle("置信度行", isOn: $showConf)
            Divider()
            Toggle("散点图", isOn: $scatter)
        } label: {
            Image(systemName: "slider.horizontal.3")
                .foregroundStyle(Color.white.opacity(0.9))
        }
        .accessibilityLabel("表格设置")
    }

    @ViewBuilder
    private var selectionLine: some View {
        if let i = selectedIndex, hours.indices.contains(i) {
            selectedLine(hour: hours[i], index: i)
        } else {
            Text("左右划看未来 48 小时，下面的天卡会跟着联动")
                .font(.caption).foregroundStyle(Color.white.opacity(0.65))
        }
    }

    private func selectedLine(hour: HourlyWeather, index: Int) -> some View {
        HStack(spacing: 8) {
            Text("\(dayPrefix(index: index))\(WeatherFormat.hourLabel(unixTime: hour.time, utcOffsetSeconds: response.utcOffsetSeconds)) \(hour.condition ?? "") \(WeatherFormat.temp(hour.temp))")
                .font(.subheadline.weight(.semibold)).foregroundStyle(Color.white)
            diffTag(hour: hour)
            Spacer()
            Button("各源明细") { onSelect(hour) }
                .font(.caption.weight(.semibold))
                .foregroundStyle(Color.cyan)
        }
    }

    private func dayPrefix(index: Int) -> String {
        let indices = hourDayIndices
        guard indices.indices.contains(index) else { return "" }
        switch indices[index] {
        case 0: return "今天 "
        case 1: return "明天 "
        default:
            if days.indices.contains(indices[index]) {
                return WeatherFormat.weekdayLabel(dateString: days[indices[index]].date,
                                                  isToday: false) + " "
            }
            return ""
        }
    }

    @ViewBuilder
    private func diffTag(hour: HourlyWeather) -> some View {
        let yesterdayTemp = response.yesterdayHourly?
            .first { abs($0.time - (hour.time - 86400)) < 1800 }?.temp
        if let yesterdayTemp, let temp = hour.temp {
            let diff = temp - yesterdayTemp
            Text(diff >= 0
                 ? "比昨天同小时高 \(Int(diff.rounded()))°"
                 : "比昨天同小时低 \(Int(abs(diff).rounded()))°")
                .font(.caption.weight(.semibold))
                .padding(.horizontal, 8).padding(.vertical, 3)
                .background((diff >= 0 ? Color.orange : Color.cyan).opacity(0.35), in: Capsule())
                .foregroundStyle(Color.white)
        }
    }

    private var legendRow: some View {
        HStack(spacing: 16) {
            HStack(spacing: 6) {
                Capsule().fill(Color(red: 0.30, green: 0.95, blue: 0.55))
                    .frame(width: 22, height: 3)
                Text("当前温度")
            }
            HStack(spacing: 6) {
                DashedLine()
                    .stroke(Color.white.opacity(0.55),
                            style: StrokeStyle(lineWidth: 2, dash: [4, 3]))
                    .frame(width: 22, height: 3)
                Text("24h 前温度")
            }
            Spacer()
        }
        .font(.caption)
        .foregroundStyle(Color.white.opacity(0.7))
    }

    // MARK: - 表格主体（左固定行名 + 右横滑）

    private var tableBody: some View {
        HStack(alignment: .top, spacing: 4) {
            labelColumn
            ScrollView(.horizontal) {
                tableContent
            }
            .scrollIndicators(.hidden)
            .scrollPosition(id: $scrolledID, anchor: .leading)
        }
    }

    private var labelColumn: some View {
        VStack(alignment: .trailing, spacing: spacing) {
            Color.clear.frame(width: 40, height: headerH)
            rowLabel("温度", height: chartH)
            if showAir { rowLabel("空气", height: rowH) }
            if showUV { rowLabel("紫外线", height: rowH) }
            if showWind { rowLabel("风力", height: rowH) }
            if showGust { rowLabel("阵风", height: rowH) }
            if showRain { rowLabel("降雨", height: rowH) }
            if showConf { rowLabel("置信", height: rowH) }
            Color.clear.frame(width: 40, height: timeH)
        }
        .frame(width: 40)
    }

    private func rowLabel(_ text: String, height: CGFloat) -> some View {
        Text(text)
            .font(.caption.weight(.medium))
            .foregroundStyle(Color.white.opacity(0.75))
            .frame(width: 40, height: height, alignment: .trailing)
    }

    private var tableContent: some View {
        ZStack(alignment: .topLeading) {
            VStack(alignment: .leading, spacing: spacing) {
                headerColumns
                tempChart
                    .frame(width: CGFloat(hours.count) * colW, height: chartH)
                colorRows
                timeRow
            }
            // 滚动锚点列（scrollPosition 认这些 id）
            HStack(spacing: 0) {
                ForEach(hours.indices, id: \.self) { i in
                    Color.clear.frame(width: colW, height: 1).id(i)
                }
            }
            .scrollTargetLayout()
        }
    }

    // MARK: - 列头（日期 pill / 图标 / 状况）

    private var headerColumns: some View {
        HStack(spacing: 0) {
            ForEach(hours.indices, id: \.self) { i in
                columnHeader(hour: hours[i], index: i)
            }
        }
        .frame(height: headerH)
    }

    private func columnHeader(hour: HourlyWeather, index: Int) -> some View {
        Button {
            Haptics.tap()
            selectedIndex = selectedIndex == index ? nil : index
            let indices = hourDayIndices
            if indices.indices.contains(index) {
                linkedDayIndex = indices[index]
            }
        } label: {
            columnHeaderLabel(hour: hour, index: index)
        }
        .buttonStyle(.plain)
    }

    private func columnHeaderLabel(hour: HourlyWeather, index: Int) -> some View {
        let night = WeatherStyle.isNight(unixTime: hour.time, response: response)
        let indices = hourDayIndices
        let isNewDay = index == 0
            || (indices.indices.contains(index) && indices.indices.contains(index - 1)
                && indices[index] != indices[index - 1])
        return VStack(spacing: 4) {
            datePill(index: index, isNewDay: isNewDay)
            Image(systemName: WeatherStyle.symbolName(condition: hour.condition, isNight: night))
                .font(.title3)
                .foregroundStyle(WeatherStyle.symbolColor(condition: hour.condition, isNight: night))
                .frame(height: 24)
            Text(hour.condition ?? "--")
                .font(.caption2)
                .foregroundStyle(Color.white.opacity(0.85))
                .lineLimit(1)
        }
        .frame(width: colW, height: headerH)
        .background(selectedIndex == index ? Color.white.opacity(0.16) : Color.clear,
                    in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .contentShape(Rectangle())
    }

    @ViewBuilder
    private func datePill(index: Int, isNewDay: Bool) -> some View {
        let indices = hourDayIndices
        if isNewDay, indices.indices.contains(index), days.indices.contains(indices[index]) {
            let day = days[indices[index]]
            Text("\(shortDate(day.date)) \(WeatherFormat.weekdayLabel(dateString: day.date, isToday: indices[index] == 0))")
                .font(.caption2.weight(.bold))
                .foregroundStyle(Color.white)
                .padding(.horizontal, 6).padding(.vertical, 2)
                .background(Color(red: 0.15, green: 0.55, blue: 0.45).opacity(0.75),
                            in: Capsule())
                .fixedSize()
        } else {
            Text(" ").font(.caption2).padding(.vertical, 2)
        }
    }

    private func shortDate(_ dateString: String) -> String {
        let parts = dateString.split(separator: "-")
        guard parts.count == 3 else { return dateString }
        return "\(parts[1])/\(parts[2])"
    }

    // MARK: - 温度折线（绿线 + 数字 + 24h 前虚线 + 渐变填充）

    private var yesterdayTemps: [Double?] {
        hours.map { hour in
            response.yesterdayHourly?
                .first { abs($0.time - (hour.time - 86400)) < 1800 }?.temp
        }
    }

    private var tempChart: some View {
        GeometryReader { geo in
            chart(size: geo.size)
        }
    }

    private func chart(size: CGSize) -> some View {
        let temps: [Double] = hours.compactMap { $0.temp }
        let yTemps: [Double] = yesterdayTemps.compactMap { $0 }
        let all = temps + yTemps
        let lo = (all.min() ?? 0) - 1.5
        let hi = (all.max() ?? 1) + 2.0
        let h = size.height
        return ZStack {
            fillPath(lo: lo, hi: hi, height: h)
                .fill(LinearGradient(
                    colors: [Color(red: 0.30, green: 0.95, blue: 0.55).opacity(0.35),
                             Color(red: 0.30, green: 0.95, blue: 0.55).opacity(0.02)],
                    startPoint: .top, endPoint: .bottom))
            yesterdayLine(lo: lo, hi: hi, height: h)
            if !scatter {
                linePath(lo: lo, hi: hi, height: h)
                    .stroke(Color(red: 0.30, green: 0.95, blue: 0.55),
                            style: StrokeStyle(lineWidth: 2.5, lineCap: .round, lineJoin: .round))
            }
            selectedGuide(height: h)
            dots(lo: lo, hi: hi, height: h)
            tempLabels(lo: lo, hi: hi, height: h)
        }
    }

    private func chartPoint(_ i: Int, _ v: Double, lo: Double, hi: Double, height: CGFloat) -> CGPoint {
        CGPoint(x: CGFloat(i) * colW + colW / 2,
                y: height - CGFloat((v - lo) / max(hi - lo, 0.1)) * (height - 34) - 12)
    }

    private func linePath(lo: Double, hi: Double, height: CGFloat) -> Path {
        Path { path in
            var started = false
            for (i, hour) in hours.enumerated() {
                guard let v = hour.temp else { continue }
                let p = chartPoint(i, v, lo: lo, hi: hi, height: height)
                if started { path.addLine(to: p) } else { path.move(to: p); started = true }
            }
        }
    }

    private func fillPath(lo: Double, hi: Double, height: CGFloat) -> Path {
        Path { path in
            var started = false
            var lastX: CGFloat = 0
            var firstX: CGFloat = 0
            for (i, hour) in hours.enumerated() {
                guard let v = hour.temp else { continue }
                let p = chartPoint(i, v, lo: lo, hi: hi, height: height)
                if started {
                    path.addLine(to: p)
                } else {
                    path.move(to: CGPoint(x: p.x, y: height))
                    path.addLine(to: p)
                    firstX = p.x
                    started = true
                }
                lastX = p.x
            }
            if started {
                path.addLine(to: CGPoint(x: lastX, y: height))
                path.addLine(to: CGPoint(x: firstX, y: height))
                path.closeSubpath()
            }
        }
    }

    private func yesterdayLine(lo: Double, hi: Double, height: CGFloat) -> some View {
        let values = yesterdayTemps
        return Path { path in
            var started = false
            for i in values.indices {
                guard let v = values[i] else { continue }
                let p = chartPoint(i, v, lo: lo, hi: hi, height: height)
                if started { path.addLine(to: p) } else { path.move(to: p); started = true }
            }
        }
        .stroke(Color.white.opacity(0.55),
                style: StrokeStyle(lineWidth: 2, dash: [5, 4]))
    }

    @ViewBuilder
    private func selectedGuide(height: CGFloat) -> some View {
        if let i = selectedIndex, hours.indices.contains(i) {
            Rectangle()
                .fill(Color.white.opacity(0.25))
                .frame(width: 1, height: height)
                .position(x: CGFloat(i) * colW + colW / 2, y: height / 2)
        }
    }

    private func dots(lo: Double, hi: Double, height: CGFloat) -> some View {
        ForEach(hours.indices, id: \.self) { i in
            dot(index: i, lo: lo, hi: hi, height: height)
        }
    }

    @ViewBuilder
    private func dot(index i: Int, lo: Double, hi: Double, height: CGFloat) -> some View {
        if let v = hours[i].temp {
            let p = chartPoint(i, v, lo: lo, hi: hi, height: height)
            Circle()
                .fill(Color(red: 0.10, green: 0.25, blue: 0.18))
                .overlay {
                    Circle().stroke(Color(red: 0.30, green: 0.95, blue: 0.55),
                                    lineWidth: 2)
                }
                .frame(width: selectedIndex == i ? 11 : 7,
                       height: selectedIndex == i ? 11 : 7)
                .position(p)
        }
    }

    private func tempLabels(lo: Double, hi: Double, height: CGFloat) -> some View {
        ForEach(hours.indices, id: \.self) { i in
            tempLabel(index: i, lo: lo, hi: hi, height: height)
        }
    }

    @ViewBuilder
    private func tempLabel(index i: Int, lo: Double, hi: Double, height: CGFloat) -> some View {
        if let v = hours[i].temp {
            let p = chartPoint(i, v, lo: lo, hi: hi, height: height)
            Text(WeatherFormat.temp(v))
                .font(.caption.weight(.bold).monospacedDigit())
                .foregroundStyle(selectedIndex == i
                                 ? Color.yellow
                                 : Color(red: 0.55, green: 1.0, blue: 0.70))
                .position(x: p.x, y: max(p.y - 14, 8))
        }
    }

    // MARK: - 色块行

    @ViewBuilder
    private var colorRows: some View {
        if showAir {
            colorRow(cells: hours.map { airCell($0.aqi) })
        }
        if showUV {
            let fallback = response.daily?.first?.uvMax
            colorRow(cells: hours.map { uvCell($0.uvIndex ?? fallback) })
        }
        if showWind {
            colorRow(cells: hours.map { windCell($0.windKmh) })
        }
        if showGust {
            colorRow(cells: hours.map { windCell($0.windGustKmh) })
        }
        if showRain {
            colorRow(cells: hours.map { rainCell($0.rainProb) })
        }
        if showConf {
            colorRow(cells: hours.indices.map { confCell(index: $0) })
        }
    }

    private struct CellSpec {
        var text: String
        var color: Color
    }

    private func colorRow(cells: [CellSpec]) -> some View {
        HStack(spacing: 0) {
            ForEach(cells.indices, id: \.self) { i in
                Text(cells[i].text)
                    .font(.caption2.weight(.semibold).monospacedDigit())
                    .foregroundStyle(Color.white)
                    .lineLimit(1)
                    .frame(width: colW - 6, height: rowH - 6)
                    .background(cells[i].color.opacity(0.60),
                                in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                    .frame(width: colW, height: rowH)
            }
        }
    }

    private func airCell(_ v: Double?) -> CellSpec {
        guard let v else { return CellSpec(text: "--", color: .white.opacity(0.3)) }
        let n = Int(v.rounded())
        switch v {
        case ..<51: return CellSpec(text: "\(n)优", color: Color(red: 0.10, green: 0.65, blue: 0.55))
        case ..<101: return CellSpec(text: "\(n)良", color: Color(red: 0.75, green: 0.70, blue: 0.15))
        case ..<151: return CellSpec(text: "\(n)轻污", color: .orange)
        case ..<201: return CellSpec(text: "\(n)中污", color: .red)
        default: return CellSpec(text: "\(n)重污", color: .purple)
        }
    }

    private func uvCell(_ v: Double?) -> CellSpec {
        guard let v else { return CellSpec(text: "--", color: .white.opacity(0.3)) }
        let n = Int(v.rounded())
        switch v {
        case ..<1: return CellSpec(text: "\(n)无", color: Color(red: 0.15, green: 0.60, blue: 0.35))
        case ..<3: return CellSpec(text: "\(n)很弱", color: Color(red: 0.25, green: 0.70, blue: 0.30))
        case ..<6: return CellSpec(text: "\(n)弱", color: Color(red: 0.80, green: 0.75, blue: 0.20))
        case ..<8: return CellSpec(text: "\(n)中等", color: .orange)
        case ..<11: return CellSpec(text: "\(n)强", color: .red)
        default: return CellSpec(text: "\(n)极强", color: .purple)
        }
    }

    /// km/h 转蒲福风级
    private func windLevel(_ kmh: Double) -> Int {
        let bounds: [Double] = [1, 6, 12, 20, 29, 39, 50, 62, 75, 89, 103, 118]
        for (i, bound) in bounds.enumerated() {
            if kmh < bound { return i }
        }
        return 12
    }

    private func windCell(_ v: Double?) -> CellSpec {
        guard let v else { return CellSpec(text: "--", color: .white.opacity(0.3)) }
        let level = windLevel(v)
        let color: Color
        switch level {
        case ..<3: color = Color(red: 0.25, green: 0.45, blue: 0.65)
        case ..<5: color = Color(red: 0.20, green: 0.60, blue: 0.75)
        case ..<7: color = .orange
        default: color = .red
        }
        return CellSpec(text: "\(level)级", color: color)
    }

    private func rainCell(_ v: Double?) -> CellSpec {
        guard let v else { return CellSpec(text: "--", color: .white.opacity(0.3)) }
        let n = Int(v.rounded())
        let color: Color
        switch v {
        case ..<10: color = Color(red: 0.30, green: 0.40, blue: 0.55)
        case ..<30: color = Color(red: 0.20, green: 0.50, blue: 0.85)
        case ..<60: color = Color(red: 0.15, green: 0.40, blue: 0.95)
        default: color = Color(red: 0.45, green: 0.25, blue: 0.85)
        }
        return CellSpec(text: "\(n)%", color: color)
    }

    private func confCell(index: Int) -> CellSpec {
        guard let conf = ConfidenceCalc.hourly(hours[index], index: index) else {
            return CellSpec(text: "--", color: .white.opacity(0.3))
        }
        return CellSpec(text: "\(conf.percent)%", color: conf.color)
    }

    // MARK: - 底部时间轴

    private var timeRow: some View {
        HStack(spacing: 0) {
            ForEach(hours.indices, id: \.self) { i in
                Text(i == 0
                     ? "现在"
                     : timeText(hour: hours[i]))
                    .font(.caption.weight(i == 0 ? .bold : .medium).monospacedDigit())
                    .foregroundStyle(i == 0
                                     ? Color(red: 0.55, green: 1.0, blue: 0.70)
                                     : Color.white.opacity(0.80))
                    .frame(width: colW, height: timeH)
            }
        }
    }

    private func timeText(hour: HourlyWeather) -> String {
        let h = WeatherFormat.hourOfDay(unixTime: hour.time,
                                        utcOffsetSeconds: response.utcOffsetSeconds)
        return String(format: "%02d:00", h)
    }
}

/// 图例虚线
private struct DashedLine: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.move(to: CGPoint(x: rect.minX, y: rect.midY))
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.midY))
        return path
    }
}
