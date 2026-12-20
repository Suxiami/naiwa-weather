import SwiftUI

struct ContentView: View {
    @StateObject private var viewModel = WeatherViewModel()
    @Environment(\.scenePhase) private var scenePhase

    @State private var showSettings = false
    @State private var didGuideToSettings = false
    @State private var selectedHour: HourlyWeather?
    @State private var selectedDay: DailyWeather?

    var body: some View {
        NavigationStack {
            ZStack {
                WeatherStyle.skyGradient(for: viewModel.response)
                    .ignoresSafeArea()

                ScrollView {
                    VStack(spacing: 16) {
                        if !viewModel.isConfigured {
                            onboardingCard
                        } else if let response = viewModel.response {
                            header(response: response)
                            if let warnings = response.warnings, !warnings.isEmpty {
                                warningsCard(warnings: warnings, response: response)
                            }
                            if let summary = response.minutelySummary, !summary.isEmpty {
                                minutelyCard(summary: summary)
                            }
                            metricGrid(response: response)
                            hourlyCard(response: response)
                            dailyCard(response: response)
                            sourceStatusCard(response: response)
                            footer(response: response)
                        } else if viewModel.isLoading {
                            loadingView
                        } else {
                            emptyView
                        }

                        if let errorMessage = viewModel.errorMessage, viewModel.isConfigured {
                            errorBanner(message: errorMessage)
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.top, 8)
                    .padding(.bottom, 32)
                }
                .scrollIndicators(.hidden)
                .refreshable {
                    await viewModel.refresh(force: true)
                }
            }
            .navigationTitle("")
            .navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(.hidden, for: .navigationBar)
            .toolbarColorScheme(.dark, for: .navigationBar)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        showSettings = true
                    } label: {
                        Image(systemName: "gearshape.fill")
                            .foregroundStyle(.white)
                    }
                    .accessibilityLabel("设置")
                }
                if viewModel.isLoading {
                    ToolbarItem(placement: .topBarLeading) {
                        ProgressView()
                            .tint(.white)
                    }
                }
            }
        }
        .sheet(isPresented: $showSettings) {
            SettingsView {
                Task { await viewModel.configurationDidChange() }
            }
        }
        .sheet(item: $selectedHour) { hour in
            HourlyDetailView(
                hour: hour,
                utcOffsetSeconds: viewModel.response?.utcOffsetSeconds
            )
        }
        .sheet(item: $selectedDay) { day in
            DailyDetailView(
                day: day,
                isToday: viewModel.response?.daily?.first?.date == day.date
            )
        }
        .task {
            if viewModel.isConfigured {
                await viewModel.refresh(force: false)
            } else if !didGuideToSettings {
                // 首次启动未配置：直接引导去设置填写接口地址和令牌。
                didGuideToSettings = true
                showSettings = true
            }
        }
        .onChange(of: scenePhase) { _, newPhase in
            if newPhase == .active {
                Task { await viewModel.refreshIfStale() }
            }
        }
    }

    // MARK: - 未配置引导

    private var onboardingCard: some View {
        GlassCard {
            VStack(spacing: 14) {
                Image(systemName: "cloud.sun.fill")
                    .font(.system(size: 52))
                    .foregroundStyle(.yellow)
                Text("奶娃天气")
                    .font(.title.weight(.semibold))
                    .foregroundStyle(.white)
                Text("多源共识天气。先填写你自己的接口地址和访问令牌，App 只调用这一个接口，不保存任何数据源密钥。")
                    .font(.subheadline)
                    .foregroundStyle(.white.opacity(0.85))
                    .multilineTextAlignment(.center)
                Button {
                    showSettings = true
                } label: {
                    Text("去设置填写")
                        .font(.headline)
                        .foregroundStyle(.white)
                        .padding(.horizontal, 28)
                        .padding(.vertical, 12)
                        .background(Color.white.opacity(0.25), in: Capsule())
                }
            }
            .padding(24)
            .frame(maxWidth: .infinity)
        }
        .padding(.top, 48)
    }

    private var loadingView: some View {
        VStack(spacing: 14) {
            ProgressView()
                .tint(.white)
                .scaleEffect(1.4)
            Text("正在定位并拉取多源天气…")
                .font(.subheadline)
                .foregroundStyle(.white.opacity(0.85))
        }
        .padding(.top, 120)
    }

    private var emptyView: some View {
        GlassCard {
            VStack(spacing: 12) {
                Image(systemName: "cloud.slash.fill")
                    .font(.system(size: 40))
                    .foregroundStyle(.white.opacity(0.8))
                Text("暂无天气数据")
                    .font(.headline)
                    .foregroundStyle(.white)
                Text("下拉刷新，或检查设置里的接口地址和令牌。")
                    .font(.subheadline)
                    .foregroundStyle(.white.opacity(0.8))
                Button("重新拉取") {
                    Task { await viewModel.refresh(force: true) }
                }
                .buttonStyle(.bordered)
                .tint(.white)
            }
            .padding(24)
            .frame(maxWidth: .infinity)
        }
        .padding(.top, 64)
    }

    private func errorBanner(message: String) -> some View {
        GlassCard(cornerRadius: 14) {
            Label(message, systemImage: "exclamationmark.triangle.fill")
                .font(.footnote)
                .foregroundStyle(.white)
                .padding(12)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    // MARK: - 首屏头部

    private func header(response: WeatherResponse) -> some View {
        let current = response.current
        let today = response.daily?.first
        return VStack(spacing: 4) {
            HStack(spacing: 4) {
                Image(systemName: "location.fill")
                    .font(.footnote)
                Text(viewModel.placeName)
                    .font(.title3.weight(.medium))
            }
            .foregroundStyle(.white)
            .shadow(color: .black.opacity(0.15), radius: 4, y: 1)

            if let note = viewModel.locationNote {
                Text(note)
                    .font(.footnote)
                    .foregroundStyle(.white.opacity(0.8))
            }

            Text(WeatherFormat.temp(current?.temp))
                .font(.system(size: 104, weight: .thin, design: .rounded))
                .foregroundStyle(.white)
                .shadow(color: .black.opacity(0.12), radius: 6, y: 2)
                .padding(.leading, 18) // 抵消度号占宽，让数字视觉居中

            HStack(spacing: 8) {
                Text(current?.condition ?? "--")
                    .font(.title3.weight(.medium))
                if let votes = current?.votes {
                    Text("\(votes) 票共识")
                        .font(.footnote.weight(.semibold))
                        .padding(.horizontal, 10)
                        .padding(.vertical, 4)
                        .background(Color.white.opacity(0.25), in: Capsule())
                }
            }
            .foregroundStyle(.white)

            if let today {
                Text("最高 \(WeatherFormat.temp(today.tmax))  最低 \(WeatherFormat.temp(today.tmin))")
                    .font(.subheadline)
                    .foregroundStyle(.white.opacity(0.9))
            }

            if let updated = WeatherFormat.timeLabel(
                iso8601: response.updatedAt,
                utcOffsetSeconds: response.utcOffsetSeconds
            ) {
                Text("\(updated) 更新")
                    .font(.caption)
                    .foregroundStyle(.white.opacity(0.7))
            }
        }
        .padding(.top, 12)
        .padding(.bottom, 4)
    }

    // MARK: - 预警 / 分钟降水

    private func warningsCard(warnings: [WeatherWarning], response: WeatherResponse) -> some View {
        VStack(spacing: 10) {
            ForEach(warnings) { warning in
                GlassCard(cornerRadius: 16) {
                    VStack(alignment: .leading, spacing: 6) {
                        HStack(spacing: 8) {
                            Image(systemName: "exclamationmark.triangle.fill")
                                .foregroundStyle(.orange)
                            Text(warning.title ?? "\(warning.type ?? "天气")预警")
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(.white)
                            Spacer()
                            if let level = warning.level {
                                Text(level)
                                    .font(.caption.weight(.bold))
                                    .foregroundStyle(.white)
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 3)
                                    .background(warningLevelColor(level), in: Capsule())
                            }
                        }
                        if let text = warning.text, !text.isEmpty {
                            Text(text)
                                .font(.footnote)
                                .foregroundStyle(.white.opacity(0.9))
                        }
                        HStack(spacing: 8) {
                            if let sender = warning.sender {
                                Text(sender)
                            }
                            if let expire = WeatherFormat.timeLabel(
                                iso8601: warning.expireAt,
                                utcOffsetSeconds: response.utcOffsetSeconds
                            ) {
                                Text("\(expire) 前有效")
                            }
                        }
                        .font(.caption)
                        .foregroundStyle(.white.opacity(0.7))
                    }
                    .padding(14)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
        }
    }

    private func warningLevelColor(_ level: String) -> Color {
        if level.contains("红") { return .red }
        if level.contains("橙") { return .orange }
        if level.contains("黄") { return Color(red: 0.85, green: 0.65, blue: 0.0) }
        if level.contains("蓝") { return .blue }
        return .orange
    }

    private func minutelyCard(summary: String) -> some View {
        GlassCard(cornerRadius: 16) {
            HStack(spacing: 10) {
                Image(systemName: "cloud.rain.fill")
                    .foregroundStyle(Color(red: 0.65, green: 0.85, blue: 1.0))
                Text(summary)
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(.white)
                Spacer()
            }
            .padding(14)
        }
    }

    // MARK: - 四格指标

    private func metricGrid(response: WeatherResponse) -> some View {
        let current = response.current
        let rainProb = response.hourly?.first?.rainProb ?? response.daily?.first?.rainProb
        let columns = [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)]
        return LazyVGrid(columns: columns, spacing: 12) {
            metricCell(
                title: "体感温度",
                systemImage: "thermometer.medium",
                value: WeatherFormat.temp(current?.feelsLike)
            )
            metricCell(
                title: "湿度",
                systemImage: "humidity.fill",
                value: WeatherFormat.percent(current?.humidity)
            )
            metricCell(
                title: "风速",
                systemImage: "wind",
                value: current?.windKmh.map { "\(Int($0.rounded())) km/h" } ?? "--"
            )
            metricCell(
                title: "降雨概率",
                systemImage: "drop.fill",
                value: WeatherFormat.percent(rainProb)
            )
        }
    }

    private func metricCell(title: String, systemImage: String, value: String) -> some View {
        GlassCard(cornerRadius: 18) {
            VStack(alignment: .leading, spacing: 8) {
                Label(title, systemImage: systemImage)
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(.white.opacity(0.75))
                Text(value)
                    .font(.title2.weight(.medium).monospacedDigit())
                    .foregroundStyle(.white)
            }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    // MARK: - 逐小时

    private func hourlyCard(response: WeatherResponse) -> some View {
        let hours = Array((response.hourly ?? []).prefix(24))
        return GlassCard {
            VStack(alignment: .leading, spacing: 12) {
                CardTitle(text: "逐小时预报", systemImage: "clock.fill")
                if hours.isEmpty {
                    Text("暂无逐小时数据")
                        .font(.subheadline)
                        .foregroundStyle(.white.opacity(0.8))
                } else {
                    ScrollView(.horizontal) {
                        HStack(spacing: 6) {
                            ForEach(hours.indices, id: \.self) { index in
                                let hour = hours[index]
                                Button {
                                    selectedHour = hour
                                } label: {
                                    hourlyColumn(
                                        hour: hour,
                                        isNow: index == 0,
                                        utcOffsetSeconds: response.utcOffsetSeconds
                                    )
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                    .scrollIndicators(.hidden)
                }
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func hourlyColumn(hour: HourlyWeather, isNow: Bool, utcOffsetSeconds: Int?) -> some View {
        let hourOfDay = WeatherFormat.hourOfDay(unixTime: hour.time, utcOffsetSeconds: utcOffsetSeconds)
        let night = WeatherStyle.isNight(hour: hourOfDay)
        return VStack(spacing: 8) {
            Text(isNow ? "现在" : WeatherFormat.hourLabel(unixTime: hour.time, utcOffsetSeconds: utcOffsetSeconds))
                .font(.footnote.weight(isNow ? .bold : .medium))
                .foregroundStyle(.white.opacity(isNow ? 1 : 0.85))
            Image(systemName: WeatherStyle.symbolName(condition: hour.condition, isNight: night))
                .font(.title3)
                .foregroundStyle(WeatherStyle.symbolColor(condition: hour.condition, isNight: night))
                .frame(height: 26)
            Text(
                (hour.rainProb ?? 0) > 0
                    ? WeatherFormat.percent(hour.rainProb)
                    : " "
            )
            .font(.caption2.weight(.semibold).monospacedDigit())
            .foregroundStyle(Color(red: 0.65, green: 0.85, blue: 1.0))
            Text(WeatherFormat.temp(hour.temp))
                .font(.headline.monospacedDigit())
                .foregroundStyle(.white)
        }
        .frame(width: 56)
        .padding(.vertical, 8)
        .background(
            isNow ? Color.white.opacity(0.16) : Color.clear,
            in: RoundedRectangle(cornerRadius: 14, style: .continuous)
        )
        .contentShape(Rectangle())
    }

    // MARK: - 逐日

    private func dailyCard(response: WeatherResponse) -> some View {
        let days = Array((response.daily ?? []).prefix(7))
        let weekMin = days.compactMap(\.tmin).min()
        let weekMax = days.compactMap(\.tmax).max()
        return GlassCard {
            VStack(alignment: .leading, spacing: 6) {
                CardTitle(text: "7 天预报", systemImage: "calendar")
                    .padding(.bottom, 4)
                if days.isEmpty {
                    Text("暂无逐日数据")
                        .font(.subheadline)
                        .foregroundStyle(.white.opacity(0.8))
                } else {
                    ForEach(days.indices, id: \.self) { index in
                        let day = days[index]
                        Button {
                            selectedDay = day
                        } label: {
                            dailyRow(
                                day: day,
                                isToday: index == 0,
                                weekMin: weekMin,
                                weekMax: weekMax
                            )
                        }
                        .buttonStyle(.plain)
                        if index < days.count - 1 {
                            Divider()
                                .overlay(Color.white.opacity(0.18))
                        }
                    }
                }
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func dailyRow(
        day: DailyWeather,
        isToday: Bool,
        weekMin: Double?,
        weekMax: Double?
    ) -> some View {
        HStack(spacing: 10) {
            Text(WeatherFormat.weekdayLabel(dateString: day.date, isToday: isToday))
                .font(.subheadline.weight(isToday ? .bold : .medium))
                .foregroundStyle(.white)
                .frame(width: 44, alignment: .leading)

            VStack(spacing: 2) {
                Image(systemName: WeatherStyle.symbolName(condition: day.condition, isNight: false))
                    .foregroundStyle(WeatherStyle.symbolColor(condition: day.condition, isNight: false))
                Text(
                    (day.rainProb ?? 0) > 0
                        ? WeatherFormat.percent(day.rainProb)
                        : " "
                )
                .font(.caption2.weight(.semibold).monospacedDigit())
                .foregroundStyle(Color(red: 0.65, green: 0.85, blue: 1.0))
            }
            .frame(width: 40)

            Text(WeatherFormat.temp(day.tmin))
                .font(.subheadline.monospacedDigit())
                .foregroundStyle(.white.opacity(0.8))
                .frame(width: 40, alignment: .trailing)

            temperatureBar(tmin: day.tmin, tmax: day.tmax, weekMin: weekMin, weekMax: weekMax)

            Text(WeatherFormat.temp(day.tmax))
                .font(.subheadline.weight(.semibold).monospacedDigit())
                .foregroundStyle(.white)
                .frame(width: 40, alignment: .leading)
        }
        .padding(.vertical, 6)
        .contentShape(Rectangle())
    }

    /// 最低–最高温度条：按全周范围定位，冷蓝到暖橙渐变。
    private func temperatureBar(
        tmin: Double?,
        tmax: Double?,
        weekMin: Double?,
        weekMax: Double?
    ) -> some View {
        GeometryReader { proxy in
            ZStack(alignment: .leading) {
                Capsule()
                    .fill(Color.black.opacity(0.22))
                if let tmin, let tmax, let weekMin, let weekMax, weekMax > weekMin {
                    let span = weekMax - weekMin
                    let start = CGFloat((tmin - weekMin) / span)
                    let width = max(CGFloat((tmax - tmin) / span), 0.04)
                    Capsule()
                        .fill(
                            LinearGradient(
                                colors: [
                                    Color(red: 0.35, green: 0.75, blue: 1.0),
                                    Color(red: 0.45, green: 0.90, blue: 0.75),
                                    Color(red: 1.0, green: 0.80, blue: 0.35),
                                    Color(red: 1.0, green: 0.55, blue: 0.30),
                                ],
                                startPoint: .leading,
                                endPoint: .trailing
                            )
                        )
                        .frame(width: proxy.size.width * width)
                        .offset(x: proxy.size.width * start)
                }
            }
        }
        .frame(height: 6)
    }

    // MARK: - 数据源状态

    private func sourceStatusCard(response: WeatherResponse) -> some View {
        let statuses = response.sourceStatus ?? []
        return GlassCard {
            VStack(alignment: .leading, spacing: 10) {
                CardTitle(text: "数据源状态", systemImage: "antenna.radiowaves.left.and.right")
                if statuses.isEmpty {
                    Text("暂无数据源状态")
                        .font(.subheadline)
                        .foregroundStyle(.white.opacity(0.8))
                } else {
                    ForEach(statuses) { status in
                        HStack(spacing: 10) {
                            Circle()
                                .fill(status.ok ? Color.green : Color.red)
                                .frame(width: 9, height: 9)
                            Text(status.source)
                                .font(.subheadline.weight(.medium))
                                .foregroundStyle(.white)
                            Spacer()
                            Text(status.ok ? "正常" : (status.error ?? "异常"))
                                .font(.footnote)
                                .foregroundStyle(.white.opacity(0.75))
                                .lineLimit(1)
                        }
                    }
                }
                Text("每家一票，不加权。数据来源：和风天气、彩云天气、心知天气、Open-Meteo、MET Norway")
                    .font(.footnote)
                    .foregroundStyle(.white.opacity(0.7))
                    .padding(.top, 2)
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func footer(response: WeatherResponse) -> some View {
        VStack(spacing: 4) {
            if let timezone = response.timezone {
                Text("时区 \(timezone)")
            }
            Text("点逐小时或某一天可看各源明细和投票拆分")
        }
        .font(.caption)
        .foregroundStyle(.white.opacity(0.6))
        .multilineTextAlignment(.center)
        .padding(.top, 4)
    }
}
