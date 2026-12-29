import SwiftUI

private struct DetailRow: Identifiable {
    var label: String
    var value: String
    var id: String { label }
}

struct HourlyDetailView: View {
    let hour: HourlyWeather
    let utcOffsetSeconds: Int?
    var response: WeatherResponse? = nil
    var hourIndex: Int = 0

    private var isNight: Bool {
        WeatherStyle.isNight(unixTime: hour.time, response: response)
    }

    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                Section {
                    HStack(alignment: .firstTextBaseline, spacing: 12) {
                        Image(systemName: WeatherStyle.symbolName(
                            condition: hour.condition,
                            isNight: isNight
                        ))
                        .font(.title)
                        .foregroundStyle(WeatherStyle.symbolColor(condition: hour.condition, isNight: isNight))
                        VStack(alignment: .leading, spacing: 2) {
                            Text("\(hour.condition ?? "--") \(WeatherFormat.temp(hour.temp))")
                                .font(.title3.weight(.semibold))
                            Text(detailLine)
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                        }
                    }
                    .padding(.vertical, 4)
                }

                if let conf = ConfidenceCalc.hourly(hour, index: hourIndex) {
                    Section {
                        ConfidenceSectionView(confidence: conf)
                            .padding(.vertical, 4)
                    }
                }

                Section {
                    VoteDetailView(voteDetail: hour.voteDetail, votes: hour.votes)
                        .padding(.vertical, 4)
                }

                if !detailRows.isEmpty {
                    Section("详细数据") {
                        ForEach(detailRows) { row in
                            LabeledContent(row.label, value: row.value)
                        }
                    }
                }

                Section("各数据源") {
                    if let sources = hour.sources, !sources.isEmpty {
                        ForEach(sources) { source in
                            SourceCurrentRow(source: source, isNight: isNight)
                        }
                    } else {
                        Text("暂无各源数据")
                            .foregroundStyle(.secondary)
                    }
                }
            }
            .navigationTitle(WeatherFormat.hourLabel(unixTime: hour.time, utcOffsetSeconds: utcOffsetSeconds))
            .wListStyle()
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成") { dismiss() }
                }
            }
        }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
    }

    private var detailRows: [DetailRow] {
        var rows: [DetailRow] = []
        if let v = hour.feelsLike { rows.append(DetailRow(label: "体感温度", value: WeatherFormat.temp(v))) }
        if let v = hour.precipMm { rows.append(DetailRow(label: "降水量", value: WeatherFormat.precipMm(v))) }
        if let v = hour.snowfallCm, v > 0 {
            rows.append(DetailRow(label: "降雪量", value: String(format: "%.1f cm", v)))
        }
        if let v = hour.humidity { rows.append(DetailRow(label: "湿度", value: WeatherFormat.percent(v))) }
        if let v = hour.dewPoint { rows.append(DetailRow(label: "露点", value: WeatherFormat.temp(v))) }
        if let v = hour.windKmh {
            let dir = WeatherFormat.windDirectionName(degree: hour.windDirDegree)
            rows.append(DetailRow(label: "风速", value: dir == "--" ? WeatherFormat.wind(v) : "\(dir) \(WeatherFormat.wind(v))"))
        }
        if let v = hour.windGustKmh { rows.append(DetailRow(label: "阵风", value: WeatherFormat.wind(v))) }
        if let v = hour.visibilityKm {
            rows.append(DetailRow(label: "能见度", value: WeatherFormat.visibilityKm(v)))
        }
        if let v = hour.cloudCover { rows.append(DetailRow(label: "云量", value: WeatherFormat.percent(v))) }
        if let v = hour.uvIndex { rows.append(DetailRow(label: "紫外线", value: "\(Int(v.rounded()))")) }
        if let v = hour.pressure { rows.append(DetailRow(label: "气压", value: "\(Int(v.rounded())) hPa")) }
        if let v = hour.aqi { rows.append(DetailRow(label: "AQI", value: "\(Int(v.rounded()))")) }
        return rows
    }

    private var detailLine: String {
        var parts: [String] = []
        if let range = hour.tempRange, range.count == 2 {
            parts.append("各源 \(WeatherFormat.tempValue(range[0]))°–\(WeatherFormat.tempValue(range[1]))°")
        }
        if let rainProb = hour.rainProb {
            var text = "降雨概率 \(WeatherFormat.percent(rainProb))"
            if let rainProbMax = hour.rainProbMax {
                text += "（最高 \(WeatherFormat.percent(rainProbMax))）"
            }
            parts.append(text)
        }
        return parts.isEmpty ? "—" : parts.joined(separator: " · ")
    }
}

struct DailyDetailView: View {
    let day: DailyWeather
    let isToday: Bool
    var dayIndex: Int = 0

    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                Section {
                    HStack(alignment: .firstTextBaseline, spacing: 12) {
                        Image(systemName: WeatherStyle.symbolName(condition: day.condition, isNight: false))
                            .font(.title)
                            .foregroundStyle(WeatherStyle.symbolColor(condition: day.condition, isNight: false))
                        VStack(alignment: .leading, spacing: 2) {
                            Text("\(day.condition ?? "--") \(WeatherFormat.tempValue(day.tmin))°–\(WeatherFormat.temp(day.tmax))")
                                .font(.title3.weight(.semibold))
                            if let rainProb = day.rainProb {
                                Text("降雨概率 \(WeatherFormat.percent(rainProb))")
                                    .font(.subheadline)
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                    .padding(.vertical, 4)
                }

                if let conf = ConfidenceCalc.daily(day, index: dayIndex) {
                    Section {
                        ConfidenceSectionView(confidence: conf)
                            .padding(.vertical, 4)
                    }
                }

                Section {
                    VoteDetailView(voteDetail: day.voteDetail, votes: day.votes)
                        .padding(.vertical, 4)
                }

                if !detailRows.isEmpty {
                    Section("详细数据") {
                        ForEach(detailRows) { row in
                            LabeledContent(row.label, value: row.value)
                        }
                    }
                }

                Section("各数据源") {
                    if let sources = day.sources, !sources.isEmpty {
                        ForEach(sources) { source in
                            SourceDailyRow(source: source)
                        }
                    } else {
                        Text("暂无各源数据")
                            .foregroundStyle(.secondary)
                    }
                }
            }
            .navigationTitle(
                "\(WeatherFormat.weekdayLabel(dateString: day.date, isToday: isToday)) \(WeatherFormat.monthDayLabel(dateString: day.date))"
            )
            .wListStyle()
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成") { dismiss() }
                }
            }
        }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
    }

    private var detailRows: [DetailRow] {
        var rows: [DetailRow] = []
        if let v = day.conditionDay, !v.isEmpty {
            rows.append(DetailRow(label: "白天天气", value: v))
        }
        if let v = day.conditionNight, !v.isEmpty {
            rows.append(DetailRow(label: "夜间天气", value: v))
        }
        if day.feelsLikeMax != nil || day.feelsLikeMin != nil {
            rows.append(DetailRow(
                label: "体感最高 / 最低",
                value: "\(WeatherFormat.temp(day.feelsLikeMax)) / \(WeatherFormat.temp(day.feelsLikeMin))"))
        }
        if let v = day.precipMm {
            rows.append(DetailRow(label: "降水量", value: WeatherFormat.precipMm(v)))
        }
        if let v = day.snowfallCm, v > 0 {
            rows.append(DetailRow(label: "降雪量", value: String(format: "%.1f cm", v)))
        }
        if let v = day.humidity {
            rows.append(DetailRow(label: "湿度", value: WeatherFormat.percent(v)))
        }
        if let v = day.cloudCover {
            rows.append(DetailRow(label: "云量", value: WeatherFormat.percent(v)))
        }
        if let v = day.visibilityKm {
            rows.append(DetailRow(label: "能见度", value: WeatherFormat.visibilityKm(v)))
        }
        if let v = day.sunshineHours {
            rows.append(DetailRow(label: "日照时长", value: String(format: "%.1f 小时", v)))
        }
        if let v = day.uvMax {
            rows.append(DetailRow(label: "紫外线峰值", value: "\(Int(v.rounded()))"))
        }
        if let v = day.windMaxKmh {
            let dir = WeatherFormat.windDirectionName(degree: day.windDirDegree)
            rows.append(DetailRow(
                label: "最大风速",
                value: dir == "--" ? WeatherFormat.wind(v) : "\(dir) \(WeatherFormat.wind(v))"))
        }
        if let v = day.windGustMaxKmh {
            rows.append(DetailRow(label: "最大阵风", value: WeatherFormat.wind(v)))
        }
        if let v = day.aqi {
            rows.append(DetailRow(label: "AQI", value: "\(Int(v.rounded()))"))
        }
        return rows
    }
}

struct CurrentDetailView: View {
    let response: WeatherResponse
    @Environment(\.dismiss) private var dismiss

    private var current: CurrentWeather? { response.current }
    private var isNight: Bool {
        WeatherStyle.isNight(at: Date(), response: response)
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    HStack(alignment: .firstTextBaseline, spacing: 12) {
                        Image(systemName: WeatherStyle.symbolName(
                            condition: current?.condition, isNight: isNight))
                            .font(.title)
                            .foregroundStyle(WeatherStyle.symbolColor(
                                condition: current?.condition, isNight: isNight))
                        VStack(alignment: .leading, spacing: 2) {
                            Text("\(current?.condition ?? "--") \(WeatherFormat.temp(current?.temp))")
                                .font(.title3.weight(.semibold))
                            Text("体感 \(WeatherFormat.temp(current?.feelsLike)) · 湿度 \(WeatherFormat.percent(current?.humidity)) · 风 \(WeatherFormat.wind(current?.windKmh))")
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                        }
                    }
                    .padding(.vertical, 4)
                }
                if let conf = ConfidenceCalc.current(current) {
                    Section {
                        ConfidenceSectionView(confidence: conf)
                            .padding(.vertical, 4)
                    }
                }
                Section {
                    VoteDetailView(voteDetail: current?.voteDetail, votes: current?.votes)
                        .padding(.vertical, 4)
                }
                Section("各数据源") {
                    let sources = (current?.sources ?? []).filter { $0.note != "预报参考" }
                    if !sources.isEmpty {
                        ForEach(sources) { source in
                            SourceCurrentRow(source: source, isNight: isNight)
                        }
                        let silent = sources.filter { $0.condition == nil }
                        if !silent.isEmpty {
                            Text("\(silent.map { SourceLabel.displayName($0.source) }.joined(separator: "、"))无实况状况，未参与状况投票，温度仍参与。")
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                        }
                    } else {
                        Text("暂无各源数据").foregroundStyle(.secondary)
                    }
                }
            }
            .navigationTitle("当前天气详情")
            .wListStyle()
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成") { dismiss() }
                }
            }
        }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
    }
}

struct SourceDetailView: View {
    let status: SourceStatus
    let response: WeatherResponse
    @Environment(\.dismiss) private var dismiss
    @State private var showHourly = false
    @State private var showDebug = false

    private func matches(_ candidate: String?) -> Bool {
        guard let candidate, !candidate.isEmpty else { return false }
        return candidate == status.source
            || candidate.hasPrefix(status.source + "·")
            || status.source.hasPrefix(candidate + "·")
    }

    private var currentRow: SourceCurrent? {
        response.current?.sources?.first { matches($0.source) }
    }

    private var hourlyRows: [(hour: HourlyWeather, row: SourceCurrent)] {
        (response.hourly ?? []).compactMap { hour in
            hour.sources?.first { matches($0.source) }.map { (hour, $0) }
        }
    }

    private var dailyRows: [(day: DailyWeather, row: SourceDaily)] {
        (response.daily ?? []).compactMap { day in
            day.sources?.first { matches($0.source) }.map { (day, $0) }
        }
    }

    private var warnings: [WeatherWarning] {
        (response.warnings ?? []).filter { matches($0.source) }
    }

    private var indices: [LifeIndex] {
        (response.indices ?? []).filter { matches($0.source) }
    }

    private var stations: [NearbyStation] {
        (response.nearbyStations ?? []).filter { matches($0.source) }
    }

    private var debugEntries: [DebugEntry] {
        (response.debug?.entries ?? []).filter { matches($0.source) }
    }

    private var airQuality: AirQuality? {
        guard let air = response.airQuality, matches(air.source) else { return nil }
        return air
    }

    private var isQWeather: Bool { status.source == "和风" }
    private var isFujian: Bool { status.source == "福建气象" }

    private var hasAnyData: Bool {
        currentRow != nil || !hourlyRows.isEmpty || !dailyRows.isEmpty
            || !warnings.isEmpty || !indices.isEmpty || !stations.isEmpty
            || airQuality != nil
            || (isQWeather && response.astronomy != nil)
            || (isFujian && (response.perceivedTip != nil
                || response.extremeText != nil || response.fjArea != nil))
    }

    var body: some View {
        NavigationStack {
            List {
                headerSection
                if !hasAnyData {
                    Section {
                        Text("本次未拉到该源数据")
                            .foregroundStyle(.secondary)
                    }
                }
                if let row = currentRow { currentSection(row) }
                if !hourlyRows.isEmpty { hourlySection }
                if !dailyRows.isEmpty { dailySection }
                if !warnings.isEmpty { warningSection }
                if !indices.isEmpty { indexSection }
                if let air = airQuality { airSection(air) }
                if isQWeather, let astro = response.astronomy { astronomySection(astro) }
                if isFujian { fujianSection }
                if !stations.isEmpty { stationSection }
                if !debugEntries.isEmpty { debugSection }
            }
            .navigationTitle(SourceLabel.displayName(status.source))
            .wListStyle()
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成") { dismiss() }
                }
            }
        }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
    }

    private var headerSection: some View {
        Section {
            HStack(spacing: 10) {
                Circle()
                    .fill(status.ok ? Color.green : Color.red)
                    .frame(width: 10, height: 10)
                VStack(alignment: .leading, spacing: 2) {
                    Text(SourceLabel.displayName(status.source))
                        .font(.headline)
                    Text(statusText)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .padding(.vertical, 4)
            if !summaryText.isEmpty {
                Text(summaryText)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
    }

    private var statusText: String {
        let note = status.error?.trimmingCharacters(in: .whitespacesAndNewlines)
        if let note, !note.isEmpty { return note }
        return status.ok ? "正常" : "异常"
    }

    private var summaryText: String {
        var parts: [String] = []
        if currentRow != nil { parts.append("实况") }
        if !hourlyRows.isEmpty { parts.append("逐小时 \(hourlyRows.count) 条") }
        if !dailyRows.isEmpty { parts.append("逐日 \(dailyRows.count) 天") }
        if !warnings.isEmpty { parts.append("预警 \(warnings.count) 条") }
        if !indices.isEmpty { parts.append("生活指数 \(indices.count) 项") }
        if airQuality != nil { parts.append("空气质量") }
        if isQWeather && response.astronomy != nil { parts.append("天文") }
        if !stations.isEmpty { parts.append("附近站 \(stations.count) 个") }
        return parts.joined(separator: " · ")
    }

    private func currentSection(_ row: SourceCurrent) -> some View {
        Section("实况") {
            HStack(spacing: 12) {
                Image(systemName: WeatherStyle.symbolName(
                    condition: row.condition,
                    isNight: WeatherStyle.isNight(at: Date(), response: response)))
                    .font(.title2)
                    .foregroundStyle(WeatherStyle.symbolColor(
                        condition: row.condition,
                        isNight: WeatherStyle.isNight(at: Date(), response: response)))
                    .frame(width: 36, height: 32)
                Text("\(row.condition ?? "无实况状况") \(WeatherFormat.temp(row.temp))")
                    .font(.title3.weight(.semibold))
            }
            .padding(.vertical, 2)
            if let rainProb = row.rainProb {
                LabeledContent("降雨概率", value: WeatherFormat.percent(rainProb))
            }
            if let observedAt = row.observedAt {
                LabeledContent("观测时间", value: timeText(epoch: observedAt))
            }
            if let note = row.note, !note.isEmpty {
                LabeledContent("标注", value: note)
            }
        }
    }

    private var hourlySection: some View {
        Section {
            DisclosureGroup(isExpanded: $showHourly) {
                ForEach(Array(hourlyRows.enumerated()), id: \.offset) { pair in
                    hourlyRow(hour: pair.element.hour, row: pair.element.row)
                }
            } label: {
                Text("逐小时 \(hourlyRows.count) 条")
                    .font(.subheadline.weight(.medium))
            }
        }
    }

    private func hourlyRow(hour: HourlyWeather, row: SourceCurrent) -> some View {
        HStack(spacing: 8) {
            Text(hourText(epoch: hour.time))
                .font(.footnote.monospacedDigit())
                .foregroundStyle(.secondary)
                .frame(width: 86, alignment: .leading)
            Image(systemName: WeatherStyle.symbolName(
                condition: row.condition,
                isNight: WeatherStyle.isNight(unixTime: hour.time, response: response)))
                .foregroundStyle(WeatherStyle.symbolColor(
                    condition: row.condition,
                    isNight: WeatherStyle.isNight(unixTime: hour.time, response: response)))
                .frame(width: 28, height: 24)
            Text(row.condition ?? "--")
                .font(.subheadline)
                .lineLimit(1)
            Spacer(minLength: 4)
            Text(WeatherFormat.temp(row.temp))
                .font(.subheadline.monospacedDigit())
            if let rainProb = row.rainProb {
                HStack(spacing: 2) {
                    Image(systemName: "drop.fill").font(.caption2)
                    Text(WeatherFormat.percent(rainProb))
                        .font(.footnote.monospacedDigit())
                }
                .foregroundStyle(.blue)
                .frame(width: 52, alignment: .trailing)
            }
        }
        .padding(.vertical, 2)
    }

    private var dailySection: some View {
        Section("逐日") {
            ForEach(Array(dailyRows.enumerated()), id: \.offset) { pair in
                dailyRow(day: pair.element.day, row: pair.element.row)
            }
        }
    }

    private func dailyRow(day: DailyWeather, row: SourceDaily) -> some View {
        HStack(spacing: 8) {
            VStack(alignment: .leading, spacing: 1) {
                Text(WeatherFormat.weekdayLabel(
                    dateString: day.date,
                    isToday: response.daily?.first?.date == day.date))
                    .font(.subheadline.weight(.medium))
                Text(WeatherFormat.monthDayLabel(dateString: day.date))
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
            .frame(width: 64, alignment: .leading)
            Image(systemName: WeatherStyle.symbolName(condition: row.condition, isNight: false))
                .foregroundStyle(WeatherStyle.symbolColor(condition: row.condition, isNight: false))
                .frame(width: 28, height: 24)
            Text(row.condition ?? "--")
                .font(.subheadline)
                .lineLimit(1)
            Spacer(minLength: 4)
            Text("\(WeatherFormat.tempValue(row.tmin))° / \(WeatherFormat.tempValue(row.tmax))°")
                .font(.subheadline.monospacedDigit())
            if let rainProb = row.rainProb {
                HStack(spacing: 2) {
                    Image(systemName: "drop.fill").font(.caption2)
                    Text(WeatherFormat.percent(rainProb))
                        .font(.footnote.monospacedDigit())
                }
                .foregroundStyle(.blue)
                .frame(width: 52, alignment: .trailing)
            }
        }
        .padding(.vertical, 2)
    }

    private var warningSection: some View {
        Section("预警") {
            ForEach(Array(warnings.enumerated()), id: \.offset) { pair in
                let warning = pair.element
                VStack(alignment: .leading, spacing: 4) {
                    Text(warning.title ?? "天气预警")
                        .font(.subheadline.weight(.semibold))
                        .fixedSize(horizontal: false, vertical: true)
                    let meta = [warning.type, warning.level, warning.sender]
                        .compactMap { $0 }
                        .filter { !$0.isEmpty }
                        .joined(separator: " · ")
                    if !meta.isEmpty {
                        Text(meta).font(.footnote).foregroundStyle(.secondary)
                    }
                    if let text = warning.text, !text.isEmpty {
                        Text(text)
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    if let expire = WeatherFormat.timeLabel(
                        iso8601: warning.expireAt,
                        utcOffsetSeconds: response.utcOffsetSeconds) {
                        Text("\(expire) 前有效")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                }
                .padding(.vertical, 2)
            }
        }
    }

    private var indexSection: some View {
        Section("生活指数") {
            ForEach(Array(indices.enumerated()), id: \.offset) { pair in
                let index = pair.element
                VStack(alignment: .leading, spacing: 2) {
                    HStack {
                        Text(index.name).font(.subheadline.weight(.medium))
                        Spacer()
                        let value = [index.category, index.level]
                            .compactMap { $0 }
                            .filter { !$0.isEmpty }
                            .joined(separator: " · ")
                        if !value.isEmpty {
                            Text(value)
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                        }
                    }
                    if let text = index.text, !text.isEmpty, text != index.category {
                        Text(text)
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .padding(.vertical, 2)
            }
        }
    }

    private func airSection(_ air: AirQuality) -> some View {
        Section("空气质量") {
            if let aqi = air.aqi {
                LabeledContent("AQI", value: "\(Int(aqi.rounded()))")
            }
            if let category = air.category, !category.isEmpty {
                LabeledContent("等级", value: category)
            }
            if let level = air.level, !level.isEmpty {
                LabeledContent("级别", value: level)
            }
            if let primary = air.primaryPollutant, !primary.isEmpty {
                LabeledContent("首要污染物", value: primary)
            }
            ForEach(air.pollutants ?? []) { pollutant in
                if let value = pollutant.value {
                    LabeledContent(
                        pollutant.name,
                        value: "\(trimmedNumber(value)) \(pollutant.unit ?? "")"
                            .trimmingCharacters(in: .whitespaces))
                }
            }
            if let advice = air.advice, !advice.isEmpty {
                Text(advice)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private func astronomySection(_ astro: AstronomyInfo) -> some View {
        Section("天文") {
            if let value = WeatherFormat.timeLabel(
                iso8601: astro.sunrise, utcOffsetSeconds: response.utcOffsetSeconds) {
                LabeledContent("日出", value: value)
            }
            if let value = WeatherFormat.timeLabel(
                iso8601: astro.sunset, utcOffsetSeconds: response.utcOffsetSeconds) {
                LabeledContent("日落", value: value)
            }
            if let value = WeatherFormat.timeLabel(
                iso8601: astro.moonrise, utcOffsetSeconds: response.utcOffsetSeconds) {
                LabeledContent("月出", value: value)
            }
            if let value = WeatherFormat.timeLabel(
                iso8601: astro.moonset, utcOffsetSeconds: response.utcOffsetSeconds) {
                LabeledContent("月落", value: value)
            }
            if let phase = astro.moonPhase, !phase.isEmpty {
                LabeledContent("月相", value: phase)
            }
            if let illumination = astro.moonIllumination {
                LabeledContent(
                    "月面照亮",
                    value: WeatherFormat.percent(
                        illumination <= 1 ? illumination * 100 : illumination))
            }
        }
    }

    @ViewBuilder
    private var fujianSection: some View {
        let rows = fujianRows
        if !rows.isEmpty {
            Section("福建气象") {
                ForEach(rows) { row in
                    VStack(alignment: .leading, spacing: 2) {
                        Text(row.label).font(.subheadline.weight(.medium))
                        Text(row.value)
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .padding(.vertical, 2)
                }
            }
        }
    }

    private var fujianRows: [DetailRow] {
        var rows: [DetailRow] = []
        if let area = response.fjArea {
            if let name = area.name, !name.isEmpty {
                rows.append(DetailRow(label: "匹配地区", value: name))
            }
            if let distance = area.distanceKm {
                rows.append(DetailRow(
                    label: "距匹配地区",
                    value: String(format: "%.1f km", distance)))
            }
        }
        if let tip = response.perceivedTip, !tip.isEmpty {
            rows.append(DetailRow(label: "体感贴士", value: tip))
        }
        if let extreme = response.extremeText, !extreme.isEmpty {
            rows.append(DetailRow(label: "极端监测", value: extreme))
        }
        return rows
    }

    private var stationSection: some View {
        Section("附近气象站") {
            ForEach(stations) { station in
                VStack(alignment: .leading, spacing: 3) {
                    HStack {
                        Text(station.name).font(.subheadline.weight(.medium))
                        Spacer()
                        Text(WeatherFormat.temp(station.temp))
                            .font(.subheadline.monospacedDigit())
                    }
                    let detail = stationDetail(station)
                    if !detail.isEmpty {
                        Text(detail)
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .padding(.vertical, 2)
            }
        }
    }

    private func stationDetail(_ station: NearbyStation) -> String {
        var parts: [String] = []
        if let condition = station.condition, !condition.isEmpty {
            parts.append(condition)
        }
        if let humidity = station.humidity {
            parts.append("湿度 \(WeatherFormat.percent(humidity))")
        }
        if let wind = station.windKmh {
            parts.append("风 \(WeatherFormat.wind(wind))")
        }
        if let gust = station.gustKmh {
            parts.append("阵风 \(WeatherFormat.wind(gust))")
        }
        if let dew = station.dewPoint {
            parts.append("露点 \(WeatherFormat.temp(dew))")
        }
        if let distance = station.distanceKm {
            parts.append(String(format: "%.1f km", distance))
        }
        if let observedAt = station.observedAt {
            parts.append("\(timeText(epoch: observedAt)) 观测")
        }
        return parts.joined(separator: " · ")
    }

    private var debugSection: some View {
        Section {
            DisclosureGroup(isExpanded: $showDebug) {
                ForEach(Array(debugEntries.enumerated()), id: \.offset) { pair in
                    debugRow(pair.element)
                }
            } label: {
                Text("拉取记录 \(debugEntries.count) 路")
                    .font(.subheadline.weight(.medium))
            }
        }
    }

    private func debugRow(_ entry: DebugEntry) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 8) {
                Circle().fill(debugColor(entry.status)).frame(width: 8, height: 8)
                Text(entry.label).font(.subheadline.weight(.medium))
                Spacer()
                Text(debugStatusText(entry.status))
                    .font(.footnote)
                    .foregroundStyle(debugColor(entry.status))
                if let ms = entry.ms {
                    Text("\(ms) ms")
                        .font(.footnote.monospacedDigit())
                        .foregroundStyle(.secondary)
                }
            }
            let meta = debugMeta(entry)
            if !meta.isEmpty {
                Text(meta).font(.footnote).foregroundStyle(.secondary)
            }
            if let error = entry.error, !error.isEmpty {
                Text(error)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            ForEach(entry.attempts ?? [], id: \.host) { attempt in
                Text("\(attempt.host)：\(attempt.result)"
                    + (attempt.ms.map { "，\($0) ms" } ?? ""))
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 2)
    }

    private func debugMeta(_ entry: DebugEntry) -> String {
        var parts: [String] = []
        if let http = entry.httpStatus { parts.append("HTTP \(http)") }
        if let age = entry.ageSec { parts.append("缓存龄 \(age) 秒") }
        return parts.joined(separator: " · ")
    }

    private func debugColor(_ status: String) -> Color {
        switch status {
        case "ok": return .green
        case "cache": return .blue
        case "stale", "backoff": return .orange
        default: return .red
        }
    }

    private func debugStatusText(_ status: String) -> String {
        switch status {
        case "ok": return "正常"
        case "cache": return "缓存"
        case "stale": return "旧缓存"
        case "backoff": return "退避"
        default: return "失败"
        }
    }

    private func hourText(epoch: Int64) -> String {
        let formatter = DateFormatter()
        formatter.dateFormat = "M月d日 H时"
        if let offset = response.utcOffsetSeconds,
           let timeZone = TimeZone(secondsFromGMT: offset) {
            formatter.timeZone = timeZone
        }
        return formatter.string(from: Date(timeIntervalSince1970: TimeInterval(epoch)))
    }

    private func timeText(epoch: Double) -> String {
        let formatter = DateFormatter()
        formatter.dateFormat = "HH:mm"
        if let offset = response.utcOffsetSeconds,
           let timeZone = TimeZone(secondsFromGMT: offset) {
            formatter.timeZone = timeZone
        }
        return formatter.string(from: Date(timeIntervalSince1970: epoch))
    }

    private func trimmedNumber(_ value: Double) -> String {
        value == value.rounded()
            ? "\(Int(value))"
            : String(format: "%.1f", value)
    }
}
