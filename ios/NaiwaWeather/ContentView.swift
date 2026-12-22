import SwiftUI

struct ContentView: View {
    @StateObject private var viewModel = WeatherViewModel()
    @Environment(\.scenePhase) private var scenePhase

    @State private var showSettings = false
    @State private var didGuideToSettings = false
    @State private var selectedHour: HourlyWeather?
    @State private var selectedDay: DailyWeather?
    @State private var showCities = false
    @State private var selectedMetric: MetricKind?
    @State private var showCurrentDetail = false
    /// 四宫格四格指标（可编辑，持久化在 SharedStore）。
    @State private var metricKinds: [MetricKind] = Self.loadMetricKinds()
    @State private var showMetricEditor = false

    private static func loadMetricKinds() -> [MetricKind] {
        let raws = SharedStore.metricGridKindRaws ?? []
        let kinds = raws.compactMap { MetricKind(rawValue: $0) }
        // 存量数据损坏/版本变化时回退默认，保证永远是 4 格不重复
        guard kinds.count == 4, Set(kinds).count == 4 else {
            return MetricKind.defaultGrid
        }
        return kinds
    }
    /// 逐小时表与 7 天卡共享滚动进度联动。
    /// 用 @State 存引用不订阅：dayIndex 变化只重绘观察它的天卡/天列表，
    /// 不拖累整屏 body 重算（@StateObject 会订阅，每跨一天整屏陪跑）。
    @State private var forecastLink: ForecastLink
    /// 滚动状态：只有背景层观察它，滚动开始/结束不触发整屏重算。
    @State private var scrollActivity: ScrollActivity
    /// 设置页关闭后 +1，强制整屏按新单位/动效开关重绘一次。
    @State private var settingsVersion = 0

    init() {
        let activity = ScrollActivity()
        let link = ForecastLink()
        link.activity = activity
        _scrollActivity = State(initialValue: activity)
        _forecastLink = State(initialValue: link)
    }

    var body: some View {
        mainContent
        .sheet(isPresented: $showSettings, onDismiss: { settingsVersion += 1 }) {
            SettingsView {
                Task { await viewModel.configurationDidChange() }
            }
        }
        .sheet(isPresented: $showCities) {
            CitySearchView(viewModel: viewModel)
        }
        .sheet(isPresented: $showCurrentDetail) {
            if let response = viewModel.response {
                CurrentDetailView(response: response)
            }
        }
        .sheet(item: $selectedHour) { hour in
            HourlyDetailView(
                hour: hour,
                utcOffsetSeconds: viewModel.response?.utcOffsetSeconds,
                response: viewModel.response,
                hourIndex: hourIndex(of: hour)
            )
        }
        .sheet(item: $selectedMetric) { kind in
            if let response = viewModel.response {
                MetricDetailView(kind: kind, response: response)
            }
        }
        .sheet(isPresented: $showMetricEditor) {
            MetricGridEditorView(kinds: $metricKinds)
        }
        .onChange(of: metricKinds) { _, newKinds in
            SharedStore.metricGridKindRaws = newKinds.map(\.rawValue)
        }
        .sheet(item: $selectedDay) { day in
            DailyDetailView(
                day: day,
                isToday: viewModel.response?.daily?.first?.date == day.date,
                dayIndex: dayIndex(of: day)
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

    private func hourIndex(of hour: HourlyWeather) -> Int {
        viewModel.response?.hourly?.firstIndex { $0.time == hour.time } ?? 0
    }

    private func dayIndex(of day: DailyWeather) -> Int {
        viewModel.response?.daily?.firstIndex { $0.date == day.date } ?? 0
    }

    private var mainContent: some View {
        // 订阅 settingsVersion：设置页改了单位/动效开关，关闭后整屏刷新一次。
        let _ = settingsVersion
        return NavigationStack {
            ZStack {
                WeatherBackgroundLayer(
                    activity: scrollActivity,
                    condition: viewModel.response?.current?.condition,
                    phase: backgroundPhase,
                    animated: SharedStore.effectsEnabled
                )
                scrollContent
            }
            .navigationTitle("")
            .navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(.hidden, for: .navigationBar)
            .toolbarColorScheme(.dark, for: .navigationBar)
            .toolbar { toolbarContent }
        }
    }

    /// 背景时段：按当天真实日出日落分白天/晨昏/夜晚，没数据时按小时估。
    private var backgroundPhase: WeatherBackgroundView.Phase {
        let now = Date()
        if let today = viewModel.response?.daily?.first,
           let sunrise = WeatherFormat.parseISO8601(today.sunrise),
           let sunset = WeatherFormat.parseISO8601(today.sunset) {
            let dawn = sunrise.addingTimeInterval(-45 * 60)...sunrise.addingTimeInterval(75 * 60)
            let dusk = sunset.addingTimeInterval(-75 * 60)...sunset.addingTimeInterval(45 * 60)
            if dawn.contains(now) || dusk.contains(now) { return .twilight }
            return WeatherStyle.isNight(at: now, response: viewModel.response)
                ? .night : .day
        }
        let hour = WeatherStyle.localHour(
            for: now, utcOffsetSeconds: viewModel.response?.utcOffsetSeconds)
        if hour == 6 || hour == 7 || hour == 17 { return .twilight }
        return WeatherStyle.isNight(hour: hour) ? .night : .day
    }

    private var scrollContent: some View {
        ScrollView {
            LazyVStack(spacing: 16) {
                homeContent
                if let errorMessage = viewModel.errorMessage, viewModel.isConfigured {
                    errorBanner(message: errorMessage)
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 8)
            .padding(.bottom, 32)
        }
        .scrollIndicators(.hidden)
        .onScrollPhaseChange { _, phase in
            let scrolling = phase == .tracking || phase == .interacting
                || phase == .decelerating
            scrollActivity.setMain(scrolling)
        }
        .refreshable {
            await viewModel.refresh(force: true)
            Haptics.success()
        }
    }

    @ViewBuilder
    private var homeContent: some View {
        if !viewModel.isConfigured {
            onboardingCard
        } else if let response = viewModel.response {
            // 首屏拆成三组（每组 ≤8 个子视图）：ViewBuilder 上限 10 个，
            // 19 个塞一个 VStack 会编译失败/类型检查超时。UI 顺序不变。
            topCards(response: response)
            middleCards(response: response)
            bottomCards(response: response)
        } else if viewModel.isLoading {
            loadingView
        } else {
            emptyView
        }
    }

    @ToolbarContentBuilder
    private var toolbarContent: some ToolbarContent {
        ToolbarItem(placement: .topBarTrailing) {
            Button {
                Haptics.tap()
                showCities = true
            } label: {
                Image(systemName: "building.2.fill")
                    .foregroundStyle(Color.white)
            }
            .accessibilityLabel("城市")
        }
        ToolbarItem(placement: .topBarTrailing) {
            Button {
                showSettings = true
            } label: {
                Image(systemName: "gearshape.fill")
                    .foregroundStyle(Color.white)
            }
            .accessibilityLabel("设置")
        }
        if viewModel.isLoading {
            ToolbarItem(placement: .topBarLeading) {
                ProgressView()
                    .tint(Color.white)
            }
        }
    }

    // MARK: - 首屏分组（每组 ≤8 个子视图）

    @ViewBuilder
    private func topCards(response: WeatherResponse) -> some View {
        header(response: response).cardAppear(0)
        fourGrid(response: response).cardAppear(1)
        TempChangeCard(response: response)
        summaryCard(response: response).cardAppear(1)
        TodayTomorrowCard(response: response) { selectedDay = $0 }
        if let warnings = response.warnings, !warnings.isEmpty {
            warningsCard(warnings: warnings, response: response)
        }
        if let summary = response.minutelySummary, !summary.isEmpty {
            minutelyCard(summary: summary)
        }
    }

    @ViewBuilder
    private func middleCards(response: WeatherResponse) -> some View {
        commuteCard(response: response).cardAppear(2)
        hourlyCard(response: response).cardAppear(3)
        HourlyTableCard(response: response, link: forecastLink) { selectedHour = $0 }
            .cardAppear(4)
        DailyScrollCard(response: response, link: forecastLink) { selectedDay = $0 }
            .cardAppear(5)
        DailyListCard(response: response, link: forecastLink) { selectedDay = $0 }
            .cardAppear(5)
        SunMoonCard(response: response).cardAppear(6)
    }

    @ViewBuilder
    private func bottomCards(response: WeatherResponse) -> some View {
        airCard(response: response).cardAppear(7)
        professionalCard(response: response).cardAppear(7)
        indicesCard(response: response).cardAppear(8)
        HistoryCard(latitude: viewModel.currentLatitude,
                    longitude: viewModel.currentLongitude).cardAppear(9)
        sourceStatusCard(response: response).cardAppear(9)
        footer(response: response)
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
        return VStack(spacing: 2) {
            HStack(spacing: 4) {
                Image(systemName: "location.fill")
                    .font(.footnote)
                Text(viewModel.placeName)
                    .font(.title2.weight(.medium))
            }
            .foregroundStyle(.white)

            if let detail = viewModel.placeDetail, detail != viewModel.placeName {
                Text(detail)
                    .font(.footnote)
                    .foregroundStyle(.white.opacity(0.75))
            }

            if let note = viewModel.locationNote {
                Text(note)
                    .font(.footnote)
                    .foregroundStyle(.white.opacity(0.8))
            }

            bigTemperature(current?.temp)

            if let feels = current?.feelsLike {
                Text("体感 \(WeatherFormat.temp(feels))")
                    .font(.headline.weight(.semibold).monospacedDigit())
                    .foregroundStyle(.white)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 5)
                    .background(Color.white.opacity(0.22), in: Capsule())
                    .padding(.top, 2)
            }

            Button {
                Haptics.tap()
                showCurrentDetail = true
            } label: {
                HStack(spacing: 8) {
                    Text(current?.condition ?? "--")
                        .font(.title3.weight(.medium))
                    if let conf = ConfidenceCalc.current(current) {
                        ConfidenceTag(confidence: conf)
                    }
                    Image(systemName: "chevron.right")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(.white.opacity(0.6))
                }
                .foregroundStyle(.white)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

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

    /// 大温度排版（学苹果天气）：SF 默认设计细字重（rounded 显幼态，已弃用），
    /// 数字大、度号小一号上标靠右上，字距收紧；左侧留白抵消度号占宽，
    /// 让数字本身视觉居中。负数/华氏三位数自动缩字号不溢出。
    private func bigTemperature(_ temp: Double?) -> some View {
        HStack(alignment: .top, spacing: 1) {
            Text(WeatherFormat.tempValue(temp))
                .font(.system(size: 112, weight: .thin))
                .tracking(-3)
                .contentTransition(.numericText())
                .animation(.spring(response: 0.6, dampingFraction: 0.85), value: temp)
            Text("°")
                .font(.system(size: 56, weight: .thin))
                .padding(.top, 14)
        }
        .foregroundStyle(.white)
        .lineLimit(1)
        .minimumScaleFactor(0.65)
        .padding(.leading, 30)
        .accessibilityLabel("当前温度 \(WeatherFormat.temp(temp))")
    }

    // MARK: - 预警 / 分钟降水

    private func warningsCard(warnings: [WeatherWarning], response: WeatherResponse) -> some View {
        VStack(spacing: 10) {
            ForEach(warnings) { warning in
                warningCard(warning: warning, response: response)
            }
        }
    }

    private func warningCard(warning: WeatherWarning, response: WeatherResponse) -> some View {
        GlassCard(cornerRadius: 16) {
            VStack(alignment: .leading, spacing: 6) {
                warningHeader(warning: warning)
                if let text = warning.text, !text.isEmpty {
                    Text(text)
                        .font(.footnote)
                        .foregroundStyle(Color.white.opacity(0.9))
                }
                warningFooter(warning: warning, response: response)
                AIWarningExplainView(response: response, placeName: viewModel.placeName)
            }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func warningHeader(warning: WeatherWarning) -> some View {
        HStack(spacing: 8) {
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundStyle(Color.orange)
            Text(warning.title ?? "\(warning.type ?? "天气")预警")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(Color.white)
            Spacer()
            if let level = warning.level {
                Text(level)
                    .font(.caption.weight(.bold))
                    .foregroundStyle(Color.white)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(warningLevelColor(level), in: Capsule())
            }
        }
    }

    private func warningFooter(warning: WeatherWarning, response: WeatherResponse) -> some View {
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
        .foregroundStyle(Color.white.opacity(0.7))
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
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 10) {
                    Image(systemName: "cloud.rain.fill")
                        .foregroundStyle(Color(red: 0.65, green: 0.85, blue: 1.0))
                    Text(summary)
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(.white)
                    Spacer()
                }
                if let points = viewModel.response?.minutely, !points.isEmpty {
                    MinutelyChartView(points: points, utcOffsetSeconds: viewModel.response?.utcOffsetSeconds)
                }
            }
            .padding(14)
        }
    }

    // MARK: - 四宫格（点开详情）

    private func fourGrid(response: WeatherResponse) -> some View {
        let columns = [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)]
        return LazyVGrid(columns: columns, spacing: 12) {
            ForEach(metricKinds.indices, id: \.self) { slot in
                metricButton(kind: metricKinds[slot], slot: slot, response: response)
            }
        }
    }

    private func metricButton(kind: MetricKind, slot: Int, response: WeatherResponse) -> some View {
        let card = kind.cardValue(response: response)
        return Button {
            Haptics.tap()
            selectedMetric = kind
        } label: {
            GlassCard(cornerRadius: 18) {
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Label(kind.title, systemImage: kind.systemImage)
                            .font(.footnote.weight(.semibold))
                            .foregroundStyle(.white.opacity(0.75))
                        Spacer()
                        Image(systemName: "chevron.right")
                            .font(.caption2.weight(.bold))
                            .foregroundStyle(.white.opacity(0.5))
                    }
                    Text(card.value)
                        .font(.title2.weight(.semibold).monospacedDigit())
                        .foregroundStyle(.white)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                    Text(card.sub.isEmpty ? " " : card.sub)
                        .font(.caption)
                        .foregroundStyle(.white.opacity(0.75))
                        .lineLimit(1)
                }
                .padding(14)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .buttonStyle(.plain)
        .contextMenu {
            Button {
                showMetricEditor = true
            } label: {
                Label("编辑四宫格", systemImage: "square.grid.2x2")
            }
            Menu {
                ForEach(MetricKind.allCases) { candidate in
                    Button {
                        replaceMetric(slot: slot, with: candidate)
                    } label: {
                        if candidate == kind {
                            Label(candidate.title, systemImage: "checkmark")
                        } else {
                            Label(candidate.title, systemImage: candidate.systemImage)
                        }
                    }
                }
            } label: {
                Label("换成其他指标", systemImage: "arrow.left.arrow.right")
            }
        }
    }

    /// 长按直接换一格：选了别格已有的就交换，不出现重复。
    private func replaceMetric(slot: Int, with kind: MetricKind) {
        Haptics.tap()
        if let other = metricKinds.firstIndex(of: kind), other != slot {
            metricKinds.swapAt(slot, other)
        } else {
            metricKinds[slot] = kind
        }
    }

    // MARK: - 专业数据

    private func professionalCard(response: WeatherResponse) -> some View {
        GlassCard {
            VStack(alignment: .leading, spacing: 12) {
                CardTitle(text: "专业数据", systemImage: "gauge.with.dots.needle.33percent")
                metricGrid(response: response)
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func metricGrid(response: WeatherResponse) -> some View {
        let current = response.current
        let rainProb = response.hourly?.first?.rainProb ?? response.daily?.first?.rainProb
        let columns = [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)]
        return LazyVGrid(columns: columns, spacing: 12) {
            // 10 格正好顶到 ViewBuilder 上限，拆两组各 5 格降低类型检查负担。
            Group {
            metricCell(
                title: "风向",
                systemImage: "location.north.line.fill",
                value: WeatherFormat.windDirectionName(degree: response.extras?.windDirDegree)
            )
            metricCell(
                title: "湿度",
                systemImage: "humidity.fill",
                value: WeatherFormat.percent(current?.humidity)
            )
            metricCell(
                title: "风速",
                systemImage: "wind",
                value: WeatherFormat.wind(current?.windKmh)
            )
            metricCell(
                title: "降雨概率",
                systemImage: "drop.fill",
                value: WeatherFormat.percent(rainProb)
            )
            metricCell(
                title: "紫外线",
                systemImage: "sun.max.fill",
                value: uvText(response: response)
            )
            }
            Group {
            metricCell(
                title: "气压",
                systemImage: "gauge.medium",
                value: response.extras?.pressure.map { "\(Int($0.rounded())) hPa" } ?? "--"
            )
            metricCell(
                title: "能见度",
                systemImage: "eye.fill",
                value: response.extras?.visibilityKm.map { "\(Int($0.rounded())) km" } ?? "--"
            )
            metricCell(
                title: "露点",
                systemImage: "drop.degreesign.fill",
                value: WeatherFormat.temp(response.extras?.dewPoint)
            )
            metricCell(
                title: "云量",
                systemImage: "cloud.fill",
                value: WeatherFormat.percent(response.extras?.cloudCover)
            )
            metricCell(
                title: "降水量",
                systemImage: "cloud.rain.fill",
                value: response.extras?.precipMm.map { String(format: "%.1f mm", $0) } ?? "--"
            )
            }
        }
    }

    private func uvText(response: WeatherResponse) -> String {
        guard let uv = response.extras?.uvIndex ?? response.daily?.first?.uvMax else { return "--" }
        let level: String
        switch uv {
        case ..<3: level = "弱"
        case ..<6: level = "中等"
        case ..<8: level = "强"
        case ..<11: level = "很强"
        default: level = "极强"
        }
        return "\(Int(uv.rounded())) \(level)"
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
                HourlyChartView(hours: hours, utcOffsetSeconds: response.utcOffsetSeconds) { hour in
                    selectedHour = hour
                }
                if hours.isEmpty {
                    Text("暂无逐小时数据")
                        .font(.subheadline)
                        .foregroundStyle(.white.opacity(0.8))
                } else {
                    ScrollView(.horizontal) {
                        LazyHStack(spacing: 6) {
                            ForEach(hours.indices, id: \.self) { index in
                                let hour = hours[index]
                                Button {
                                    Haptics.tap()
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
                    .onScrollPhaseChange { _, phase in
                        let scrolling = phase == .tracking || phase == .interacting
                            || phase == .decelerating
                        scrollActivity.setAux(scrolling)
                    }
                }
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func hourlyColumn(hour: HourlyWeather, isNow: Bool, utcOffsetSeconds: Int?) -> some View {
        let night = WeatherStyle.isNight(unixTime: hour.time, response: viewModel.response)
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
                            Text(SourceLabel.displayName(status.source))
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
                Text("数据来源：和风天气、彩云天气、GRAPES 中国气象局、心知天气、中央气象台站实况、ECMWF 欧洲、GFS 美国、ICON 德国、GSM 日本、MET 挪威")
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
            Text("点天气状况、逐小时或某一天，可看置信度、投票拆分和各源明细")
        }
        .font(.caption)
        .foregroundStyle(.white.opacity(0.6))
        .multilineTextAlignment(.center)
        .padding(.top, 4)
    }

    // MARK: - 一句话总结 / 穿衣

    private func summaryCard(response: WeatherResponse) -> some View {
        let clothing = WeatherInsights.clothing(response: response)
        return GlassCard(cornerRadius: 16) {
            VStack(alignment: .leading, spacing: 8) {
                Label(WeatherInsights.summary(response: response), systemImage: "sparkles")
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(.white)
                Divider().overlay(Color.white.opacity(0.18))
                HStack(alignment: .top, spacing: 8) {
                    Image(systemName: "tshirt.fill").foregroundStyle(.yellow)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("穿衣：\(clothing.title)")
                            .font(.subheadline.weight(.semibold)).foregroundStyle(.white)
                        if !clothing.detail.isEmpty {
                            Text(clothing.detail)
                                .font(.footnote).foregroundStyle(.white.opacity(0.85))
                        }
                    }
                }
                AISectionView(response: response, placeName: viewModel.placeName) {
                    showSettings = true
                }
            }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    // MARK: - 上下班

    @ViewBuilder
    private func commuteCard(response: WeatherResponse) -> some View {
        let slots = WeatherInsights.commuteSlots()
        if !slots.isEmpty {
            GlassCard {
                VStack(alignment: .leading, spacing: 10) {
                    CardTitle(text: "上下班天气", systemImage: "briefcase.fill")
                    ForEach(slots) { slot in
                        commuteRow(slot: slot, response: response)
                    }
                }
                .padding(16)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }

    private func commuteRow(slot: WeatherInsights.CommuteSlot,
                            response: WeatherResponse) -> some View {
        let hour = WeatherInsights.slotWeather(slot: slot, response: response)
        return HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 1) {
                Text(slot.name).font(.subheadline.weight(.medium))
                    .foregroundStyle(Color.white)
                Text(slot.range).font(.caption)
                    .foregroundStyle(Color.white.opacity(0.7))
            }
            .frame(width: 96, alignment: .leading)
            commuteRowDetail(hour: hour, response: response)
        }
    }

    @ViewBuilder
    private func commuteRowDetail(hour: HourlyWeather?,
                                  response: WeatherResponse) -> some View {
        if let hour {
            let night = WeatherStyle.isNight(unixTime: hour.time, response: response)
            Image(systemName: WeatherStyle.symbolName(condition: hour.condition, isNight: night))
                .foregroundStyle(WeatherStyle.symbolColor(condition: hour.condition, isNight: night))
                .frame(width: 26)
            Text(hour.condition ?? "--").font(.subheadline)
                .foregroundStyle(Color.white)
            Spacer()
            Text(WeatherFormat.temp(hour.temp))
                .font(.subheadline.weight(.semibold).monospacedDigit())
                .foregroundStyle(Color.white)
            if (hour.rainProb ?? 0) >= 30 {
                Label(WeatherFormat.percent(hour.rainProb), systemImage: "umbrella.fill")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(Color(red: 0.65, green: 0.85, blue: 1.0))
            }
        } else {
            Text("已过 / 暂无").font(.subheadline)
                .foregroundStyle(Color.white.opacity(0.6))
            Spacer()
        }
    }

    // MARK: - 空气质量

    @ViewBuilder
    private func airCard(response: WeatherResponse) -> some View {
        if let air = response.airQuality, let aqi = air.aqi {
            GlassCard {
                VStack(alignment: .leading, spacing: 12) {
                    CardTitle(text: "空气质量", systemImage: "aqi.medium")
                    airSummary(air: air, aqi: aqi)
                    pollutantsGrid(air: air)
                }
                .padding(16)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }

    private func airSummary(air: AirQuality, aqi: Double) -> some View {
        HStack(spacing: 16) {
            AQIGaugeView(aqi: aqi)
            VStack(alignment: .leading, spacing: 5) {
                Text(air.category ?? "--")
                    .font(.title3.weight(.semibold))
                    .foregroundStyle(Color.white)
                if let primary = air.primaryPollutant {
                    Text("首要污染物 \(primary)")
                        .font(.subheadline)
                        .foregroundStyle(Color.white.opacity(0.85))
                }
                if let advice = air.advice {
                    Text(advice).font(.footnote)
                        .foregroundStyle(Color.white.opacity(0.8))
                }
            }
            Spacer()
        }
    }

    @ViewBuilder
    private func pollutantsGrid(air: AirQuality) -> some View {
        if let pollutants = air.pollutants, !pollutants.isEmpty {
            let columns = [GridItem(.flexible()), GridItem(.flexible()), GridItem(.flexible())]
            LazyVGrid(columns: columns, spacing: 10) {
                ForEach(pollutants) { item in
                    pollutantCell(item: item)
                }
            }
        }
    }

    private func pollutantCell(item: Pollutant) -> some View {
        VStack(spacing: 1) {
            Text(item.name).font(.caption)
                .foregroundStyle(Color.white.opacity(0.7))
            Text(pollutantValueText(item: item))
                .font(.subheadline.weight(.semibold).monospacedDigit())
                .foregroundStyle(Color.white)
            Text(item.unit ?? "").font(.caption2)
                .foregroundStyle(Color.white.opacity(0.55))
        }
    }

    private func pollutantValueText(item: Pollutant) -> String {
        guard let value = item.value else { return "--" }
        if value < 10 {
            return String(format: "%.1f", value)
        }
        return "\(Int(value.rounded()))"
    }

    // MARK: - 生活指数

    @ViewBuilder
    private func indicesCard(response: WeatherResponse) -> some View {
        let indices = response.indices ?? []
        if !indices.isEmpty {
            GlassCard {
                VStack(alignment: .leading, spacing: 12) {
                    CardTitle(text: "生活指数", systemImage: "heart.text.square.fill")
                    LazyVGrid(columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)], spacing: 12) {
                        ForEach(indices) { idx in
                            VStack(alignment: .leading, spacing: 3) {
                                Label(idx.name.replacingOccurrences(of: "指数", with: ""),
                                      systemImage: indexIcon(idx.name))
                                    .font(.footnote.weight(.semibold))
                                    .foregroundStyle(.white.opacity(0.75))
                                Text(idx.category ?? "--")
                                    .font(.headline).foregroundStyle(.white)
                            }
                            .padding(12)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(Color.white.opacity(0.10), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                        }
                    }
                }
                .padding(16)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }

    private func indexIcon(_ name: String) -> String {
        if name.contains("运动") { return "figure.run" }
        if name.contains("洗车") { return "car.fill" }
        if name.contains("穿衣") { return "tshirt.fill" }
        if name.contains("钓鱼") { return "fish.fill" }
        if name.contains("紫外线") { return "sun.max.fill" }
        if name.contains("旅游") { return "airplane" }
        if name.contains("过敏") { return "allergens.fill" }
        if name.contains("舒适") { return "face.smiling.fill" }
        if name.contains("感冒") { return "cross.case.fill" }
        if name.contains("污染") { return "aqi.medium" }
        if name.contains("空调") { return "snowflake" }
        if name.contains("太阳镜") { return "sunglasses.fill" }
        if name.contains("化妆") { return "sparkles" }
        if name.contains("晾晒") { return "sun.max" }
        if name.contains("交通") { return "car.2.fill" }
        if name.contains("防晒") { return "sun.min.fill" }
        return "star.fill"
    }
}
