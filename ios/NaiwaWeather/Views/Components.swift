import SwiftUI
import UIKit

enum WTheme {
    static let page = Color(uiColor: UIColor { trait in
        trait.userInterfaceStyle == .dark
            ? UIColor.black
            : UIColor(red: 0.980, green: 0.980, blue: 0.980, alpha: 1)
    })
    static let card = Color(uiColor: UIColor { trait in
        trait.userInterfaceStyle == .dark
            ? UIColor(red: 0.110, green: 0.110, blue: 0.118, alpha: 1)
            : UIColor.white
    })
    static let cardAlt = Color(uiColor: UIColor { trait in
        trait.userInterfaceStyle == .dark
            ? UIColor(red: 0.173, green: 0.173, blue: 0.180, alpha: 1)
            : UIColor(red: 0.961, green: 0.961, blue: 0.961, alpha: 1)
    })
    static let line = Color(uiColor: UIColor { trait in
        trait.userInterfaceStyle == .dark
            ? UIColor(red: 0.220, green: 0.220, blue: 0.227, alpha: 1)
            : UIColor(red: 0.933, green: 0.933, blue: 0.933, alpha: 1)
    })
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

    init(cornerRadius: CGFloat = 12, onHero: Bool = false,
         @ViewBuilder content: () -> Content) {
        self.cornerRadius = cornerRadius
        self.onHero = onHero
        self.content = content()
    }

    var body: some View {
        content
            .background {
                if onHero {
                    RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                        .fill(.ultraThinMaterial)
                        .overlay {
                            RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                                .fill(Color.primary.opacity(0.06))
                        }
                        .overlay {
                            RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                                .strokeBorder(Color.white.opacity(0.18), lineWidth: 0.5)
                        }
                } else {
                    RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                        .fill(WTheme.card)
                        .overlay {
                            RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                                .strokeBorder(WTheme.line, lineWidth: 0.5)
                        }
                }
            }
    }
}

extension View {
    func wListStyle() -> some View {
        self
            .scrollContentBackground(.hidden)
            .contentMargins(.bottom, 96, for: .scrollContent)
            .background(WTheme.page.ignoresSafeArea())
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
        HStack(spacing: 7) {
            Image(systemName: systemImage)
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(WTheme.green)
                .frame(width: 20)
            Text(text)
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(WTheme.textMain)
                .lineLimit(1)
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
        let f = DateFormatter()
        f.dateFormat = "HH:mm"
        return f.string(from: Date(timeIntervalSince1970: epoch))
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
                .frame(width: 42, alignment: .leading)
                .layoutPriority(1)
            Spacer(minLength: 0)
            Text(WeatherFormat.temp(source.temp))
                .font(.subheadline.monospacedDigit())
                .frame(width: 42, alignment: .trailing)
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
                .frame(width: 42, alignment: .leading)
                .layoutPriority(1)
            Spacer(minLength: 0)
            Text("\(WeatherFormat.tempValue(source.tmin))° / \(WeatherFormat.tempValue(source.tmax))°")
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
