import SwiftUI

/// 点某个小时弹出的详情：共识、投票拆分、各源明细（国内源在前，按服务端顺序）。
struct HourlyDetailView: View {
    let hour: HourlyWeather
    let utcOffsetSeconds: Int?

    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                Section {
                    HStack(alignment: .firstTextBaseline, spacing: 12) {
                        Image(systemName: WeatherStyle.symbolName(
                            condition: hour.condition,
                            isNight: WeatherStyle.isNight(
                                hour: WeatherFormat.hourOfDay(
                                    unixTime: hour.time,
                                    utcOffsetSeconds: utcOffsetSeconds
                                )
                            )
                        ))
                        .font(.title)
                        .foregroundStyle(WeatherStyle.symbolColor(condition: hour.condition, isNight: false))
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

                Section {
                    VoteDetailView(voteDetail: hour.voteDetail, votes: hour.votes)
                        .padding(.vertical, 4)
                }

                Section("各数据源") {
                    if let sources = hour.sources, !sources.isEmpty {
                        ForEach(sources) { source in
                            SourceCurrentRow(source: source)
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

/// 点某天弹出的详情：共识、投票拆分、各源最高 / 最低明细。
struct DailyDetailView: View {
    let day: DailyWeather
    let isToday: Bool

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

                Section {
                    VoteDetailView(voteDetail: day.voteDetail, votes: day.votes)
                        .padding(.vertical, 4)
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
}
