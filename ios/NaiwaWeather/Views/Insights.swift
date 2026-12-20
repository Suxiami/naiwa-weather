import Foundation

/// 一句话总结 / 分歧提示 / 穿衣建议 / 上下班时段，全部本地算，不额外调接口。
enum WeatherInsights {

    static func summary(response: WeatherResponse) -> String {
        let cur = response.current
        let today = response.daily?.first
        var parts: [String] = []
        if let condition = cur?.condition {
            parts.append("现在\(condition)")
        }
        if let votes = cur?.votes, let detail = cur?.voteDetail, detail.count > 1 {
            let sorted = detail.sorted { $0.value > $1.value }
            if let top = sorted.first, let second = sorted.dropFirst().first,
               top.value - second.value <= 1 {
                parts.append("各家分歧不小，\(top.key) \(top.value) 票对\(second.key) \(second.value) 票")
            } else {
                parts.append("共识 \(votes) 票")
            }
        }
        // 未来 12 小时降雨
        let next12 = Array((response.hourly ?? []).prefix(12))
        if let rainy = next12.first(where: { ($0.rainProb ?? 0) >= 50 }) {
            let label = WeatherFormat.hourLabel(unixTime: rainy.time, utcOffsetSeconds: response.utcOffsetSeconds)
            parts.append("\(label)前后可能下雨，带伞")
        } else if let maxProb = next12.compactMap(\.rainProb).max(), maxProb < 20 {
            parts.append("未来 12 小时基本没雨")
        }
        if let today, let tmax = today.tmax, let tmin = today.tmin, tmax - tmin >= 10 {
            parts.append("昼夜温差 \(Int((tmax - tmin).rounded()))°，早晚多穿点")
        }
        if let tomorrow = response.daily?.dropFirst().first,
           let t0 = today?.tmax, let t1 = tomorrow.tmax {
            if t1 - t0 >= 4 { parts.append("明天明显升温") }
            else if t0 - t1 >= 4 { parts.append("明天明显降温") }
        }
        return parts.joined(separator: "，") + "。"
    }

    static func clothing(response: WeatherResponse) -> (title: String, detail: String) {
        // 优先用和风穿衣指数
        if let idx = response.indices?.first(where: { $0.name.contains("穿衣") }) {
            return (idx.category ?? "穿衣建议", idx.text ?? "")
        }
        let feels = response.current?.feelsLike ?? response.current?.temp ?? 15
        switch feels {
        case ..<0: return ("很冷", "羽绒服、围巾手套都安排上")
        case ..<6: return ("冷", "厚外套加毛衣，注意保暖")
        case ..<12: return ("凉", "外套或风衣，早晚加一层")
        case ..<18: return ("舒适", "薄外套或长袖就行")
        case ..<24: return ("温暖", "短袖加薄外套备用")
        case ..<30: return ("热", "短袖短裤，注意防晒补水")
        default: return ("炎热", "尽量少在户外久待，多喝水")
        }
    }

    struct CommuteSlot: Identifiable {
        var name: String
        var range: String
        var startHour: Int
        var endHour: Int
        var id: String { name }
    }

    /// 用户上下班时段：工作日四段，周六上午，周日休息。
    static func commuteSlots(for date: Date = Date()) -> [CommuteSlot] {
        let weekday = Calendar.current.component(.weekday, from: date) // 1 周日
        switch weekday {
        case 1:
            return []
        case 7:
            return [
                CommuteSlot(name: "周六上午出门", range: "7:30–8:20", startHour: 7, endHour: 9),
                CommuteSlot(name: "周六中午回来", range: "11:50–12:30", startHour: 11, endHour: 13),
            ]
        default:
            return [
                CommuteSlot(name: "早上上班", range: "7:30–8:20", startHour: 7, endHour: 9),
                CommuteSlot(name: "中午回来", range: "11:50–12:30", startHour: 11, endHour: 13),
                CommuteSlot(name: "下午上班", range: "13:30–14:10", startHour: 13, endHour: 15),
                CommuteSlot(name: "傍晚下班", range: "17:00–18:00", startHour: 17, endHour: 18),
            ]
        }
    }

    /// 某时段在逐小时里的代表数据（取时段内降雨概率最高/温度中位的那条近似）。
    static func slotWeather(slot: CommuteSlot, response: WeatherResponse) -> HourlyWeather? {
        let offset = Int64(response.utcOffsetSeconds ?? TimeZone.current.secondsFromGMT())
        // 只看今天（接口时区）的时段：晚上打开时，明早的时段不能冒充今天早上。
        let todayIndex = Int64(Date().timeIntervalSince1970) + offset
        let todayStart = todayIndex - todayIndex % 86400 - offset
        let todayHours = (response.hourly ?? []).filter {
            guard $0.time >= todayStart, $0.time < todayStart + 86400 else { return false }
            let h = WeatherFormat.hourOfDay(unixTime: $0.time, utcOffsetSeconds: response.utcOffsetSeconds)
            return h >= slot.startHour && h <= slot.endHour
        }
        return todayHours.max { ($0.rainProb ?? 0) < ($1.rainProb ?? 0) }
    }
}
