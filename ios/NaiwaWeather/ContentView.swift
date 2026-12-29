import SwiftUI

struct ContentView: View {
    @StateObject private var viewModel = WeatherViewModel()
    @Environment(\.scenePhase) private var scenePhase

    @State private var selectedTab = 0
    @State private var didGuideToSettings = false
    @State private var cardOrder: [HomeCardKind] = HomeCardKind.loadOrder()
    @State private var hiddenCards: Set<HomeCardKind> = HomeCardKind.loadHidden()
    @State private var selectedHour: HourlyWeather?
    @State private var selectedDay: DailyWeather?
    @State private var showCities = false
    @State private var selectedMetric: MetricKind?
    @State private var showCurrentDetail = false
    @State private var selectedSource: SourceStatus?

    @State private var metricKinds: [MetricKind] = Self.loadMetricKinds()
    @State private var showMetricEditor = false

    @State private var showSourceInfo = false

    private static func loadMetricKinds() -> [MetricKind] {
        let raws = SharedStore.metricGridKindRaws ?? []
        let kinds = raws.compactMap { MetricKind(rawValue: $0) }

        guard kinds.count == 4, Set(kinds).count == 4 else {
            return MetricKind.defaultGrid
        }
        return kinds
    }

    @State private var forecastLink: ForecastLink

    @State private var scrollActivity: ScrollActivity

    @State private var settingsVersion = 0

    init() {
        let activity = ScrollActivity()
        let link = ForecastLink()
        link.activity = activity
        _scrollActivity = State(initialValue: activity)
        _forecastLink = State(initialValue: link)
    }

    var body: some View {
        TabView(selection: $selectedTab) {
            mainContent
                .tabItem { Label("天气", systemImage: "cloud.sun") }
                .tag(0)
            dataTab
                .tabItem { Label("数据", systemImage: "chart.bar") }
                .tag(1)
            SettingsView(viewModel: viewModel) {
                Task { await viewModel.configurationDidChange() }
            }
            .tabItem { Label("设置", systemImage: "gearshape") }
            .tag(2)
        }
        .tint(WTheme.green)
        .onChange(of: selectedTab) { _, tab in
            if tab == 0 {
                cardOrder = HomeCardKind.loadOrder()
                hiddenCards = HomeCardKind.loadHidden()
                settingsVersion += 1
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
        .sheet(item: $selectedSource) { status in
            if let response = viewModel.response {
                SourceDetailView(status: status, response: response)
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
                didGuideToSettings = true
                selectedTab = 2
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

    private func trimmed(_ text: String?) -> String? {
        guard let text else { return nil }
        let value = text.trimmingCharacters(in: .whitespacesAndNewlines)
        return value.isEmpty ? nil : value
    }

    private var mainContent: some View {

        let _ = settingsVersion
        return NavigationStack {
            ZStack(alignment: .top) {
                WTheme.page.ignoresSafeArea()
                WeatherBackgroundLayer(
                    activity: scrollActivity,
                    condition: viewModel.response?.current?.condition,
                    phase: backgroundPhase,
                    animated: SharedStore.effectsEnabled
                )
                .frame(height: 660)
                .overlay(alignment: .bottom) {
                    LinearGradient(
                        colors: [Color.clear, WTheme.page],
                        startPoint: .top, endPoint: .bottom)
                    .frame(height: 170)
                }
                .clipped()
                .ignoresSafeArea(.container, edges: .top)
                scrollContent
                topBar
            }
            .navigationTitle("")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar(.hidden, for: .navigationBar)
        }
    }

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
            LazyVStack(spacing: 0) {
                homeContent
                if let errorMessage = viewModel.errorMessage, viewModel.isConfigured {
                    errorBanner(message: errorMessage)
                        .padding(.horizontal, 12)
                        .padding(.top, 12)
                }
            }
            .padding(.top, 54)
            .padding(.bottom, 104)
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
            heroContent(response: response)
            cardSheet(response: response)
        } else if viewModel.isLoading {
            loadingView
        } else {
            emptyView
        }
    }

    private var topBar: some View {
        HStack {
            Button {
                Haptics.tap()
                Task { await viewModel.refresh(force: true) }
            } label: {
                Group {
                    if viewModel.isLoading {
                        ProgressView()
                            .controlSize(.small)
                            .tint(Color.white)
                    } else {
                        Image(systemName: "arrow.clockwise")
                            .font(.system(size: 15, weight: .semibold))
                    }
                }
                .foregroundStyle(Color.white)
                .frame(width: 36, height: 36)
                .background(Color.black.opacity(0.22), in: Circle())
                .background(.ultraThinMaterial, in: Circle())
                .overlay(Circle().strokeBorder(Color.white.opacity(0.18), lineWidth: 0.5))
            }
            .buttonStyle(.plain)
            .disabled(viewModel.isLoading)
            .accessibilityLabel("刷新")
            Spacer()
            Button {
                Haptics.tap()
                showCities = true
            } label: {
                Image(systemName: "list.bullet")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(Color.white)
                    .frame(width: 36, height: 36)
                    .background(Color.black.opacity(0.22), in: Circle())
                .background(.ultraThinMaterial, in: Circle())
                    .overlay(Circle().strokeBorder(Color.white.opacity(0.18), lineWidth: 0.5))
            }
            .buttonStyle(.plain)
            .accessibilityLabel("城市列表")
        }
        .padding(.horizontal, 16)
        .padding(.top, 4)
    }

    @ViewBuilder
    private func heroContent(response: WeatherResponse) -> some View {
        VStack(spacing: 14) {
            header(response: response)
            fourGrid(response: response)
        }
        .padding(.horizontal, 12)
        .padding(.bottom, 14)
    }

    private func cardSheet(response: WeatherResponse) -> some View {
        LazyVStack(spacing: 12) {
            ForEach(cardOrder.filter { !hiddenCards.contains($0) }) { kind in
                cardView(kind: kind, response: response)
            }
            footer(response: response)
        }
        .padding(.horizontal, 12)
        .padding(.top, 14)
        .padding(.bottom, 8)
        .frame(maxWidth: .infinity)
        .background(
            WTheme.page,
            in: UnevenRoundedRectangle(
                topLeadingRadius: 20, bottomLeadingRadius: 0,
                bottomTrailingRadius: 0, topTrailingRadius: 20,
                style: .continuous))
        .overlay(alignment: .top) {
            UnevenRoundedRectangle(
                topLeadingRadius: 20, bottomLeadingRadius: 0,
                bottomTrailingRadius: 0, topTrailingRadius: 20,
                style: .continuous)
            .strokeBorder(WTheme.line, lineWidth: 0.5)
        }
    }

    @ViewBuilder
    private func cardView(kind: HomeCardKind, response: WeatherResponse) -> some View {
        switch kind {
        case .warnings:
            if let warnings = response.warnings, !warnings.isEmpty {
                warningsCard(warnings: warnings, response: response)
            }
        case .minutely:
            minutelyCard(response: response)
        case .summary:
            summaryCard(response: response)
        case .hourly:
            HourlyTableCard(response: response, link: forecastLink) { selectedHour = $0 }
        case .daily:
            DailyScrollCard(response: response, link: forecastLink) { selectedDay = $0 }
        case .stations:
            if let stations = response.nearbyStations, !stations.isEmpty {
                NearbyStationsCard(stations: stations)
            } else if let area = response.fjArea, let name = area.name {
                GlassCard {
                    HStack(spacing: 10) {
                        CardTitle(text: "附近气象站",
                                  systemImage: "antenna.radiowaves.left.and.right",
                                  badge: "福建气象")
                        Spacer()
                        Text(name)
                            .font(.subheadline)
                            .foregroundStyle(Color.primary.opacity(0.75))
                    }
                    .padding(14)
                }
            }
        case .air:
            airCard(response: response)
        case .indices:
            indicesCard(response: response)
        case .sun:
            SunMoonCard(response: response)
        case .today:
            VStack(spacing: 12) {
                TempChangeCard(response: response)
                TodayTomorrowCard(response: response) { selectedDay = $0 }
            }
        }
    }

    private var dataTab: some View {
        NavigationStack {
            ScrollView {
                LazyVStack(spacing: 12) {
                    if let response = viewModel.response {
                        sourceStatusCard(response: response)
                        professionalCard(response: response)
                        if let stations = response.nearbyStations, !stations.isEmpty {
                            NearbyStationsCard(stations: stations)
                        }
                        HistoryCard(latitude: viewModel.currentLatitude,
                                    longitude: viewModel.currentLongitude)
                        footer(response: response)
                    } else {
                        GlassCard {
                            VStack(spacing: 10) {
                                Image(systemName: "chart.bar")
                                    .font(.system(size: 30))
                                    .foregroundStyle(WTheme.green)
                                Text("暂无数据")
                                    .font(.headline)
                                Text("回天气页下拉刷新一次，这里会显示各源状态和投票明细。")
                                    .font(.subheadline)
                                    .foregroundStyle(Color.primary.opacity(0.7))
                                    .multilineTextAlignment(.center)
                            }
                            .padding(24)
                            .frame(maxWidth: .infinity)
                        }
                    }
                }
                .padding(.horizontal, 12)
                .padding(.top, 12)
                .padding(.bottom, 104)
            }
            .background(WTheme.page.ignoresSafeArea())
            .navigationTitle("数据")
            .navigationBarTitleDisplayMode(.inline)
            .refreshable {
                await viewModel.refresh(force: true)
                Haptics.success()
            }
        }
    }

    private var onboardingCard: some View {
        GlassCard {
            VStack(spacing: 14) {
                Image(systemName: "cloud.sun.fill")
                    .font(.system(size: 44))
                    .foregroundStyle(WTheme.green)
                Text("W")
                    .font(.title.weight(.semibold))
                    .foregroundStyle(Color.primary)
                Text("多源共识天气。先填写你自己的接口地址和访问令牌，App 只调用这一个接口，不保存任何数据源密钥。")
                    .font(.subheadline)
                    .foregroundStyle(Color.primary.opacity(0.85))
                    .multilineTextAlignment(.center)
                Button {
                    selectedTab = 2
                } label: {
                    Text("去设置填写")
                        .font(.headline)
                        .foregroundStyle(Color.white)
                        .padding(.horizontal, 28)
                        .padding(.vertical, 12)
                        .background(WTheme.green, in: Capsule())
                }
            }
            .padding(24)
            .frame(maxWidth: .infinity)
        }
        .padding(.horizontal, 12)
        .padding(.top, 48)
    }

    private var loadingView: some View {
        VStack(spacing: 12) {
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(Color.white.opacity(0.35))
                .frame(height: 180)
            ForEach(0..<3, id: \.self) { _ in
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(WTheme.card)
                    .frame(height: 110)
            }
            Text("正在拉取多源天气…")
                .font(.subheadline)
                .foregroundStyle(Color.white.opacity(0.9))
                .padding(.top, 4)
        }
        .padding(.horizontal, 12)
        .padding(.top, 24)
    }

    private var emptyView: some View {
        GlassCard {
            VStack(spacing: 12) {
                Image(systemName: "cloud.slash.fill")
                    .font(.system(size: 34))
                    .foregroundStyle(Color.primary.opacity(0.8))
                Text("暂无天气数据")
                    .font(.headline)
                    .foregroundStyle(Color.primary)
                Text("下拉刷新，或检查设置里的接口地址和令牌。")
                    .font(.subheadline)
                    .foregroundStyle(Color.primary.opacity(0.8))
                Button("重新拉取") {
                    Task { await viewModel.refresh(force: true) }
                }
                .buttonStyle(.bordered)
                .tint(Color.primary)
            }
            .padding(24)
            .frame(maxWidth: .infinity)
        }
        .padding(.horizontal, 12)
        .padding(.top, 64)
    }

    private func errorBanner(message: String) -> some View {
        GlassCard {
            Label(message, systemImage: "exclamationmark.triangle.fill")
                .font(.footnote)
                .foregroundStyle(Color.primary)
                .padding(12)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func consensusLineText(response: WeatherResponse) -> String {
        let sources = response.current?.sources ?? []
        let measured = sources.filter { $0.note == nil }.count
        let count = measured > 0 ? measured : sources.count
        var parts: [String] = []
        if count > 0 { parts.append("\(count) 家实测投票") }
        if let conf = ConfidenceCalc.current(response.current) {
            parts.append("置信度 \(conf.percent)%")
        }
        if let updated = WeatherFormat.timeLabel(
            iso8601: response.updatedAt,
            utcOffsetSeconds: response.utcOffsetSeconds) {
            parts.append("\(updated) 更新")
        }
        return parts.isEmpty ? "多源共识" : parts.joined(separator: " · ")
    }

    private func header(response: WeatherResponse) -> some View {
        let current = response.current
        let today = response.daily?.first
        return VStack(spacing: 4) {
            HStack(spacing: 5) {
                Image(systemName: "location.fill")
                    .font(.caption)
                    .foregroundStyle(Color.white.opacity(0.75))
                Text(viewModel.placeName)
                    .font(.title3.weight(.semibold))
                    .lineLimit(1)
            }
            .foregroundStyle(Color.white)

            if let note = viewModel.locationNote {
                Text(note)
                    .font(.caption)
                    .foregroundStyle(Color.white.opacity(0.75))
            }

            HStack(alignment: .lastTextBaseline, spacing: 10) {
                bigTemperature(current?.temp)
                if let feels = current?.feelsLike {
                    Text("体感 \(WeatherFormat.temp(feels))")
                        .font(.headline.weight(.semibold).monospacedDigit())
                        .contentTransition(.numericText())
                        .animation(.spring(response: 0.6, dampingFraction: 0.85), value: feels)
                        .foregroundStyle(Color.white)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 4)
                        .background(Color.white.opacity(0.18), in: Capsule())
                }
            }

            HStack(spacing: 8) {
                Text(current?.condition ?? "--")
                    .font(.title3.weight(.medium))
                if let today {
                    Text("最高 \(WeatherFormat.temp(today.tmax)) · 最低 \(WeatherFormat.temp(today.tmin))")
                        .font(.subheadline.monospacedDigit())
                        .foregroundStyle(Color.white.opacity(0.88))
                }
            }
            .foregroundStyle(Color.white)

            Button {
                Haptics.tap()
                showCurrentDetail = true
            } label: {
                HStack(spacing: 4) {
                    Text(consensusLineText(response: response))
                        .font(.caption.monospacedDigit())
                    Image(systemName: "chevron.right")
                        .font(.caption2.weight(.semibold))
                }
                .foregroundStyle(Color.white.opacity(0.78))
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .background(Color.white.opacity(0.14), in: Capsule())
                .contentShape(Capsule())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("查看投票与置信度详情")
        }
        .padding(.top, 2)
        .padding(.bottom, 2)
    }

    private func bigTemperature(_ temp: Double?) -> some View {
        HStack(alignment: .top, spacing: 0) {
            Text(WeatherFormat.tempValue(temp))
                .font(.system(size: 88, weight: .semibold, design: .rounded))
                .tracking(-1)
                .contentTransition(.numericText())
                .animation(.spring(response: 0.6, dampingFraction: 0.85), value: temp)
            Text("°")
                .font(.system(size: 36, weight: .semibold, design: .rounded))
                .padding(.top, 16)
        }
        .foregroundStyle(Color.white)
        .lineLimit(1)
        .minimumScaleFactor(0.65)
        .accessibilityLabel("当前温度 \(WeatherFormat.temp(temp))")
    }

    private func warningsCard(warnings: [WeatherWarning], response: WeatherResponse) -> some View {
        VStack(spacing: 10) {
            ForEach(warnings) { warning in
                warningCard(warning: warning, response: response)
            }
        }
    }

    private func warningCard(warning: WeatherWarning, response: WeatherResponse) -> some View {
        GlassCard {
            VStack(alignment: .leading, spacing: 6) {
                warningHeader(warning: warning)
                if let text = warning.text, !text.isEmpty {
                    Text(text)
                        .font(.footnote)
                        .foregroundStyle(Color.primary.opacity(0.9))
                }
                warningFooter(warning: warning, response: response)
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
                .foregroundStyle(Color.primary)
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
            Spacer()
            if let source = trimmed(warning.source) {
                Text("来源：\(SourceLabel.displayName(source))")
            }
        }
        .font(.caption)
        .foregroundStyle(Color.primary.opacity(0.7))
    }

    private func warningLevelColor(_ level: String) -> Color {
        if level.contains("红") { return .red }
        if level.contains("橙") { return .orange }
        if level.contains("黄") { return Color(red: 0.85, green: 0.65, blue: 0.0) }
        if level.contains("蓝") { return .blue }
        return .orange
    }

    private func minutelyCard(response: WeatherResponse) -> some View {
        let summary = trimmed(response.minutelySummary)
        let rain2h = trimmed(response.rain2hSummary)
        let nextHours = Array((response.hourly ?? []).prefix(2))
        let maxProb = nextHours.compactMap(\.rainProb).max()
        let derived: String? = {
            guard summary == nil, rain2h == nil, let maxProb else { return nil }
            if maxProb < 20 { return "未来2小时大概率无雨" }
            if maxProb >= 50 { return "未来2小时可能有雨，看逐小时" }
            return nil
        }()
        let headline = summary ?? rain2h ?? derived ?? "暂无分钟降水数据"
        let subline = (summary != nil && rain2h != nil && rain2h != summary) ? rain2h : nil
        let okNames = Set((response.sourceStatus ?? []).filter(\.ok).map(\.source))
        let badgeParts = ["和风", "彩云", "福建气象"].filter { okNames.contains($0) }
        let badge = badgeParts.isEmpty ? nil : badgeParts.joined(separator: "+")
        return GlassCard {
            VStack(alignment: .leading, spacing: 10) {
                CardTitle(text: "未来2小时降水", systemImage: "cloud.rain",
                          badge: badge)
                HStack(spacing: 10) {
                    Image(systemName: Self.precipIcon(headline))
                        .font(.system(size: 17, weight: .medium))
                        .foregroundStyle(WTheme.green)
                        .frame(width: 24, height: 24)
                        .layoutPriority(1)
                    Text(headline)
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(Color.primary)
                    Spacer()
                }
                if let subline {
                    Label(subline, systemImage: "drop")
                        .font(.footnote)
                        .foregroundStyle(Color.primary.opacity(0.85))
                }
                if let points = response.minutely, !points.isEmpty {
                    MinutelyChartView(points: points,
                                      utcOffsetSeconds: response.utcOffsetSeconds)
                }
            }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private static func precipIcon(_ text: String) -> String {
        if text.contains("雪") { return "cloud.snow" }
        if text.contains("无雨") || text.contains("无降水") || text.contains("没雨") {
            return text.contains("晴") ? "sun.max" : "cloud.sun"
        }
        if text.contains("雨") { return "cloud.rain" }
        if text.contains("多云") { return "cloud.sun" }
        if text.contains("晴") { return "sun.max" }
        if text.contains("阴") { return "cloud" }
        return "cloud"
    }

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
        let meter = metricMeter(kind: kind, response: response)
        return Button {
            Haptics.tap()
            selectedMetric = kind
        } label: {
            GlassCard(onHero: true) {
                VStack(alignment: .leading, spacing: 5) {
                    HStack(spacing: 5) {
                        Image(systemName: kind.systemImage)
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(WTheme.green)
                            .frame(width: 16)
                        Text(kind.title)
                            .font(.footnote.weight(.medium))
                            .foregroundStyle(Color.primary.opacity(0.72))
                            .lineLimit(1)
                        Spacer()
                        Image(systemName: "chevron.right")
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(Color.primary.opacity(0.45))
                    }
                    Text(card.value)
                        .font(.title3.weight(.semibold).monospacedDigit())
                        .contentTransition(.numericText())
                        .animation(.spring(response: 0.6, dampingFraction: 0.85), value: card.value)
                        .foregroundStyle(Color.primary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                    Text(card.sub.isEmpty ? " " : card.sub)
                        .font(.caption)
                        .foregroundStyle(Color.primary.opacity(0.72))
                        .lineLimit(1)
                    GeometryReader { proxy in
                        ZStack(alignment: .leading) {
                            Capsule().fill(Color.primary.opacity(0.14))
                            Capsule().fill(meter.color)
                                .frame(width: max(6, proxy.size.width * meter.fraction))
                        }
                    }
                    .frame(height: 4)
                    .padding(.top, 3)
                }
                .padding(12)
                .frame(maxWidth: .infinity, minHeight: 104, alignment: .topLeading)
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

    private func metricMeter(kind: MetricKind,
                             response: WeatherResponse) -> (fraction: CGFloat, color: Color) {
        func clamp(_ v: Double) -> CGFloat { CGFloat(min(max(v, 0.04), 1)) }
        let extras = response.extras
        switch kind {
        case .uv:
            let uv = extras?.uvIndex ?? response.daily?.first?.uvMax ?? 0
            return (clamp(uv / 11), uv < 3 ? WTheme.green : (uv < 6 ? .yellow : .orange))
        case .wind:
            let gust = extras?.windGustKmh ?? response.current?.windKmh ?? 0
            return (clamp(gust / 60), gust < 30 ? WTheme.green : .orange)
        case .humidity:
            return (clamp((response.current?.humidity ?? 0) / 100), .blue)
        case .air:
            let aqi = response.airQuality?.aqi ?? 0
            return (clamp(aqi / 200), aqi <= 50 ? WTheme.green : (aqi <= 100 ? .yellow : .orange))
        case .feels:
            let feels = response.current?.feelsLike ?? 0
            return (clamp((feels + 10) / 50), WTheme.green)
        case .rain:
            return (clamp((response.hourly?.first?.rainProb ?? 0) / 100), .blue)
        case .sun:
            return (0.5, .yellow)
        case .pressure:
            return (clamp(((extras?.pressure ?? 1013) - 960) / 100), WTheme.green)
        case .visibility:
            return (clamp((extras?.visibilityKm ?? 0) / 25), WTheme.green)
        case .dewPoint:
            return (clamp(((extras?.dewPoint ?? 0) + 10) / 40), .blue)
        }
    }

    private func replaceMetric(slot: Int, with kind: MetricKind) {
        Haptics.tap()
        if let other = metricKinds.firstIndex(of: kind), other != slot {
            metricKinds.swapAt(slot, other)
        } else {
            metricKinds[slot] = kind
        }
    }

    private func professionalCard(response: WeatherResponse) -> some View {
        GlassCard {
            VStack(alignment: .leading, spacing: 12) {
                CardTitle(text: "专业数据", systemImage: "gauge.with.dots.needle.33percent")
                metricGrid(response: response)
            }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func metricGrid(response: WeatherResponse) -> some View {
        let current = response.current
        let rainProb = response.hourly?.first?.rainProb ?? response.daily?.first?.rainProb
        let columns = [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)]
        return LazyVGrid(columns: columns, spacing: 12) {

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
        ZStack {
            VStack(alignment: .leading, spacing: 8) {
                Label(title, systemImage: systemImage)
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(Color.primary.opacity(0.75))
                Text(value)
                    .font(.title2.weight(.medium).monospacedDigit())
                    .contentTransition(.numericText())
                    .animation(.spring(response: 0.6, dampingFraction: 0.85), value: value)
                    .foregroundStyle(Color.primary)
            }
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(WTheme.cardAlt, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        }
    }

    private func sourceStatusCard(response: WeatherResponse) -> some View {
        let statuses = response.sourceStatus ?? []
        return GlassCard {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    CardTitle(text: "数据源状态", systemImage: "antenna.radiowaves.left.and.right")
                    Spacer()
                    Button {
                        Haptics.tap()
                        showSourceInfo = true
                    } label: {
                        Image(systemName: "info.circle")
                            .foregroundStyle(Color.primary.opacity(0.7))
                    }
                    .accessibilityLabel("数据源说明")
                    .popover(isPresented: $showSourceInfo) {
                        Text("这里列的是本次实际参与共识的数据源，福建气象（知天气）只在龙岩本地范围内参与；某家异常时其余源照常出结果。")
                            .font(.subheadline)
                            .padding(14)
                            .frame(width: 260)
                            .fixedSize(horizontal: false, vertical: true)
                            .presentationCompactAdaptation(.popover)
                    }
                }
                if statuses.isEmpty {
                    Text("暂无数据源状态")
                        .font(.subheadline)
                        .foregroundStyle(Color.primary.opacity(0.8))
                } else {
                    ForEach(statuses) { status in

                        let note = trimmed(status.error)
                        Button {
                            Haptics.tap()
                            selectedSource = status
                        } label: {
                            HStack(alignment: .firstTextBaseline, spacing: 10) {
                                Circle()
                                    .fill(status.ok ? Color.green : Color.red)
                                    .frame(width: 9, height: 9)
                                Text(SourceLabel.displayName(status.source))
                                    .font(.subheadline.weight(.medium))
                                    .foregroundStyle(Color.primary)
                                    .layoutPriority(1)
                                Spacer(minLength: 12)

                                Text(status.ok ? (note ?? "正常") : (note ?? "异常"))
                                    .font(.footnote)
                                    .foregroundStyle(Color.primary.opacity(status.ok && note != nil ? 0.9 : 0.75))
                                    .multilineTextAlignment(.trailing)
                                    .fixedSize(horizontal: false, vertical: true)
                                Image(systemName: "chevron.right")
                                    .font(.caption2.weight(.bold))
                                    .foregroundStyle(Color.primary.opacity(0.5))
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("\(SourceLabel.displayName(status.source))详情")
                    }
                }
                Text("数据来源：和风天气、彩云天气、GRAPES 中国气象局、心知天气、福建气象（知天气）、中央气象台站实况、ECMWF 欧洲、GFS 美国、ICON 德国、GSM 日本、MET 挪威、Visual Crossing")
                    .font(.footnote)
                    .foregroundStyle(Color.primary.opacity(0.7))
                    .padding(.top, 2)
                ForEach(response.attributions ?? [], id: \.self) { line in
                    Text(line)
                        .font(.footnote)
                        .foregroundStyle(Color.primary.opacity(0.7))
                }
            }
            .padding(14)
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
        .foregroundStyle(Color.primary.opacity(0.6))
        .multilineTextAlignment(.center)
        .padding(.top, 4)
    }

    private func summaryCard(response: WeatherResponse) -> some View {
        let clothing = WeatherInsights.clothing(response: response)
        let summary = WeatherInsights.summary(response: response)
        return GlassCard {
            VStack(alignment: .leading, spacing: 8) {
                Label(summary, systemImage: "sparkles")
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(Color.primary)
                if let keypoint = trimmed(response.forecastKeypoint),
                   keypoint != summary {
                    Label(keypoint, systemImage: "text.quote")
                        .font(.footnote)
                        .foregroundStyle(Color.primary.opacity(0.85))
                }
                Divider().overlay(WTheme.line)
                HStack(alignment: .top, spacing: 8) {
                    Image(systemName: "tshirt.fill").foregroundStyle(WTheme.green)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("穿衣：\(clothing.title)")
                            .font(.subheadline.weight(.semibold)).foregroundStyle(Color.primary)
                        if !clothing.detail.isEmpty {
                            Text(clothing.detail)
                                .font(.footnote).foregroundStyle(Color.primary.opacity(0.85))
                        }
                    }
                }
            }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    @ViewBuilder
    private func airCard(response: WeatherResponse) -> some View {
        let hourly = (response.airQualityHourly ?? []).filter { $0.aqi != nil }
        if let air = response.airQuality, let aqi = air.aqi {
            GlassCard {
                VStack(alignment: .leading, spacing: 12) {
                    CardTitle(text: "空气质量", systemImage: "aqi.medium", badge: air.source.map { SourceLabel.displayName($0) })
                    airSummary(air: air, aqi: aqi)
                    pollutantsGrid(air: air)
                    if hourly.count >= 2 {
                        AirQualityHourlyView(points: hourly,
                                             utcOffsetSeconds: response.utcOffsetSeconds)
                    }
                }
                .padding(14)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        } else if hourly.count >= 2 {

            GlassCard {
                VStack(alignment: .leading, spacing: 12) {
                    CardTitle(text: "空气质量", systemImage: "aqi.medium")
                    AirQualityHourlyView(points: hourly,
                                         utcOffsetSeconds: response.utcOffsetSeconds)
                }
                .padding(14)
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
                    .foregroundStyle(Color.primary)
                if let primary = air.primaryPollutant {
                    Text("首要污染物 \(primary)")
                        .font(.subheadline)
                        .foregroundStyle(Color.primary.opacity(0.85))
                }
                if let advice = air.advice {
                    Text(advice).font(.footnote)
                        .foregroundStyle(Color.primary.opacity(0.8))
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
                .foregroundStyle(Color.primary.opacity(0.7))
            Text(pollutantValueText(item: item))
                .font(.subheadline.weight(.semibold).monospacedDigit())
                .foregroundStyle(Color.primary)
            Text(item.unit ?? "").font(.caption2)
                .foregroundStyle(Color.primary.opacity(0.55))
        }
    }

    private func pollutantValueText(item: Pollutant) -> String {
        guard let value = item.value else { return "--" }
        if value < 10 {
            return String(format: "%.1f", value)
        }
        return "\(Int(value.rounded()))"
    }

    @ViewBuilder
    private func indicesCard(response: WeatherResponse) -> some View {
        let indices = response.indices ?? []
        if !indices.isEmpty {
            GlassCard {
                VStack(alignment: .leading, spacing: 12) {
                    CardTitle(text: "生活指数", systemImage: "heart.text.square.fill", badge: indices.first?.source.map { SourceLabel.displayName($0) })
                    LazyVGrid(columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)], spacing: 12) {
                        ForEach(indices) { idx in
                            VStack(alignment: .leading, spacing: 3) {
                                Label(idx.name.replacingOccurrences(of: "指数", with: ""),
                                      systemImage: indexIcon(idx.name))
                                    .font(.footnote.weight(.semibold))
                                    .foregroundStyle(Color.primary.opacity(0.75))
                                Text(idx.category ?? "--")
                                    .font(.headline).foregroundStyle(Color.primary)
                                if let source = trimmed(idx.source) {
                                    Text("来源：\(SourceLabel.displayName(source))")
                                        .font(.caption2)
                                        .foregroundStyle(Color.primary.opacity(0.55))
                                }
                            }
                            .padding(12)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(WTheme.cardAlt, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                        }
                    }
                }
                .padding(14)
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
