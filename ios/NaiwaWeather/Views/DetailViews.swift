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
                    if let sources = current?.sources, !sources.isEmpty {
                        ForEach(sources) { source in
                            SourceCurrentRow(source: source, isNight: isNight)
                        }

                        let silent = sources.filter { $0.condition == nil }
                        if !silent.isEmpty {
                            Text("\(silent.map { SourceLabel.displayName($0.source) }.joined(separator: "、"))无实况状况，未参与状况投票，温度仍参与。")
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                        }

                        if sources.contains(where: { $0.note == "预报参考" }) {
                            Text("实况投票只算实测源；模型源为预报参考，不计票（参与逐小时和逐日投票）。")
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                        }
                    } else {
                        Text("暂无各源数据").foregroundStyle(.secondary)
                    }
                }
            }
            .navigationTitle("当前天气详情")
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
