import SwiftUI
import UIKit

enum WTheme {
    static let page = Color(uiColor: UIColor { trait in
        trait.userInterfaceStyle == .dark
            ? UIColor(red: 0.035, green: 0.051, blue: 0.086, alpha: 1)
            : UIColor(red: 0.945, green: 0.961, blue: 0.980, alpha: 1)
    })
    static let card = Color(uiColor: UIColor { trait in
        trait.userInterfaceStyle == .dark
            ? UIColor(red: 0.086, green: 0.110, blue: 0.157, alpha: 1)
            : UIColor.white
    })
    static let cardAlt = Color(uiColor: UIColor { trait in
        trait.userInterfaceStyle == .dark
            ? UIColor(red: 0.137, green: 0.165, blue: 0.220, alpha: 1)
            : UIColor(red: 0.937, green: 0.953, blue: 0.973, alpha: 1)
    })
    static let line = Color(uiColor: UIColor { trait in
        trait.userInterfaceStyle == .dark
            ? UIColor.white.withAlphaComponent(0.10)
            : UIColor(red: 0.10, green: 0.16, blue: 0.28, alpha: 0.08)
    })
    static let radius: CGFloat = 20
    static let innerRadius: CGFloat = 14
    static let pagePadding: CGFloat = 16
    static let cardSpacing: CGFloat = 12
    static let cardPadding: CGFloat = 16
    static let anim = Animation.spring(response: 0.45, dampingFraction: 0.88)
    static let animSlow = Animation.spring(response: 0.65, dampingFraction: 0.90)
    static let green = Color(uiColor: UIColor { trait in
        trait.userInterfaceStyle == .dark
            ? UIColor(red: 0, green: 0.780, blue: 0.502, alpha: 1)
            : UIColor(red: 0, green: 0.725, blue: 0.475, alpha: 1)
    })
    static let textMain = Color(uiColor: UIColor { trait in
        trait.userInterfaceStyle == .dark
            ? UIColor.white
            : UIColor(red: 0.2, green: 0.2, blue: 0.2, alpha: 1)
    })
    static let textSub = Color(uiColor: UIColor { trait in
        trait.userInterfaceStyle == .dark
            ? UIColor(red: 0.922, green: 0.922, blue: 0.961, alpha: 0.6)
            : UIColor(red: 0.4, green: 0.4, blue: 0.4, alpha: 1)
    })
}

struct GlassCard<Content: View>: View {
    var cornerRadius: CGFloat
    var onHero: Bool
    let content: Content

    init(cornerRadius: CGFloat = WTheme.radius, onHero: Bool = false,
         @ViewBuilder content: () -> Content) {
        self.cornerRadius = cornerRadius
        self.onHero = onHero
        self.content = content()
    }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        content
            .background {
                if onHero {
                    shape.fill(Color.white.opacity(0.16))
                        .overlay { shape.fill(Color.black.opacity(0.10)) }
                        .overlay {
                            shape.fill(
                                LinearGradient(
                                    colors: [Color.white.opacity(0.14),
                                             Color.white.opacity(0.02)],
                                    startPoint: .top, endPoint: .bottom))
                        }
                        .overlay {
                            shape.strokeBorder(
                                LinearGradient(
                                    colors: [Color.white.opacity(0.32),
                                             Color.white.opacity(0.07)],
                                    startPoint: .top, endPoint: .bottom),
                                lineWidth: 0.7)
                        }
                } else {
                    shape.fill(WTheme.card.opacity(0.94))
                        .overlay {
                            shape.fill(
                                LinearGradient(
                                    colors: [Color.white.opacity(0.05), Color.clear],
                                    startPoint: .top, endPoint: .center))
                        }
                        .overlay {
                            shape.strokeBorder(WTheme.line, lineWidth: 0.7)
                        }
                }
            }
            .shadow(color: Color.black.opacity(onHero ? 0.10 : 0.05),
                    radius: onHero ? 8 : 6, y: 2)
    }
}

struct PressableStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.975 : 1)
            .opacity(configuration.isPressed ? 0.88 : 1)
            .animation(.spring(response: 0.28, dampingFraction: 0.85),
                       value: configuration.isPressed)
    }
}

struct ShimmerModifier: ViewModifier {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var phase: CGFloat = -1

    func body(content: Content) -> some View {
        content
            .overlay {
                if !reduceMotion {
                    GeometryReader { geo in
                        LinearGradient(
                            colors: [.clear, Color.white.opacity(0.22), .clear],
                            startPoint: .leading, endPoint: .trailing)
                        .frame(width: geo.size.width * 0.55)
                        .offset(x: phase * geo.size.width * 1.6)
                    }
                    .clipped()
                    .allowsHitTesting(false)
                }
            }
            .onAppear {
                guard !reduceMotion else { return }
                withAnimation(.easeInOut(duration: 1.5).repeatForever(autoreverses: false)) {
                    phase = 1
                }
            }
    }
}

extension View {
    func shimmer() -> some View { modifier(ShimmerModifier()) }
}

struct PageBackground: View {
    var body: some View {
        ZStack {
            WTheme.page
            LinearGradient(
                colors: [WTheme.green.opacity(0.10), Color.clear],
                startPoint: .top, endPoint: .center)
            RadialGradient(
                colors: [Color.blue.opacity(0.08), Color.clear],
                center: .topTrailing, startRadius: 0, endRadius: 420)
        }
        .ignoresSafeArea()
    }
}

extension View {
    func wListStyle() -> some View {
        self
            .listStyle(.insetGrouped)
            .scrollContentBackground(.hidden)
            .contentMargins(.bottom, 96, for: .scrollContent)
            .listRowBackground(WTheme.card)
            .listRowSeparatorTint(WTheme.line)
            .listRowInsets(EdgeInsets(top: 10, leading: 16, bottom: 10, trailing: 16))
            .listSectionSpacing(14)
            .background(PageBackground())
            .tint(WTheme.green)
    }
}

struct ConsensusBadge: View {
    let text: String
    var onDark: Bool = false

    var body: some View {
        Text(text)
            .font(.caption2.weight(.medium).monospacedDigit())
            .foregroundStyle(onDark ? Color.white.opacity(0.92) : WTheme.textSub)
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .background(
                onDark ? Color.white.opacity(0.18) : WTheme.cardAlt,
                in: Capsule())
            .lineLimit(1)
            .minimumScaleFactor(0.85)
    }
}

struct CardTitle: View {
    let text: String
    let systemImage: String
    var badge: String? = nil

    var body: some View {
        HStack(spacing: 9) {
            Image(systemName: systemImage)
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(WTheme.green)
                .frame(width: 28, height: 28)
                .background(WTheme.green.opacity(0.12),
                            in: RoundedRectangle(cornerRadius: 9, style: .continuous))
            Text(text)
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(WTheme.textMain)
                .lineLimit(1)
                .layoutPriority(1)
            Spacer(minLength: 8)
            if let badge, !badge.isEmpty {
                ConsensusBadge(text: badge)
            }
        }
    }
}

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

struct SourceCurrentRow: View {
    let source: SourceCurrent
    var isNight: Bool = false

    static func observedText(_ epoch: Double) -> String {
        let offset = TimeZone.current.secondsFromGMT(
            for: Date(timeIntervalSince1970: epoch))
        let daySeconds = ((Int(epoch) + offset) % 86400 + 86400) % 86400
        return String(format: "%02d:%02d", daySeconds / 3600, (daySeconds % 3600) / 60)
    }

    var body: some View {
        HStack(spacing: 6) {
            VStack(alignment: .leading, spacing: 1) {
                Text(SourceLabel.displayName(source.source))
                    .font(.subheadline.weight(.medium))
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
                if let observedAt = source.observedAt {
                    Text("\(Self.observedText(observedAt)) 观测")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                } else if let note = source.note {
                    Text(note)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
            .frame(width: 102, alignment: .leading)
            Image(systemName: WeatherStyle.symbolName(condition: source.condition, isNight: isNight))
                .font(.system(size: 20))
                .foregroundStyle(WeatherStyle.symbolColor(condition: source.condition, isNight: isNight))
                .frame(width: 30, height: 28)
                .layoutPriority(1)
            Text(source.condition ?? "--")
                .font(.subheadline)
                .lineLimit(1)
                .fixedSize(horizontal: true, vertical: false)
                .frame(minWidth: 42, alignment: .leading)
                .layoutPriority(1)
            Spacer(minLength: 0)
            Text(WeatherFormat.temp(source.temp))
                .font(.subheadline.monospacedDigit())
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                .frame(width: 46, alignment: .trailing)
            HStack(spacing: 2) {
                Image(systemName: "drop.fill")
                    .font(.caption2)
                Text(WeatherFormat.percent(source.rainProb))
                    .font(.subheadline.monospacedDigit())
            }
            .foregroundStyle(.blue)
            .frame(width: 52, alignment: .trailing)
        }
        .padding(.vertical, 4)
    }
}

struct SourceDailyRow: View {
    let source: SourceDaily

    var body: some View {
        HStack(spacing: 6) {
            Text(SourceLabel.displayName(source.source))
                .font(.subheadline.weight(.medium))
                .lineLimit(1)
                .minimumScaleFactor(0.75)
                .frame(width: 96, alignment: .leading)
            Image(systemName: WeatherStyle.symbolName(condition: source.condition, isNight: false))
                .font(.system(size: 20))
                .foregroundStyle(WeatherStyle.symbolColor(condition: source.condition, isNight: false))
                .frame(width: 30, height: 28)
                .layoutPriority(1)
            Text(source.condition ?? "--")
                .font(.subheadline)
                .lineLimit(1)
                .fixedSize(horizontal: true, vertical: false)
                .frame(minWidth: 42, alignment: .leading)
                .layoutPriority(1)
            Spacer(minLength: 0)
            Text(WeatherFormat.tempRange(low: source.tmin, high: source.tmax))
                .font(.subheadline.monospacedDigit())
            HStack(spacing: 2) {
                Image(systemName: "drop.fill")
                    .font(.caption2)
                Text(WeatherFormat.percent(source.rainProb))
                    .font(.subheadline.monospacedDigit())
            }
            .foregroundStyle(.blue)
            .frame(width: 52, alignment: .trailing)
        }
        .padding(.vertical, 4)
    }
}
