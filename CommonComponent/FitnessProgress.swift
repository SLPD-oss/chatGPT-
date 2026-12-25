import SwiftUI
import Charts

// 【UI 02｜更新】只为展示汇总现有动作。圆环采用设计稿的参考刻度，不写入个人方案或参与风险计算。
struct FitActivity {
    static let energyScale = 600.0
    static let minutesScale = 60.0

    let energy: Double
    let minutes: Double
    let hasStrength: Bool

    init(records: [TrainingRecordModel]) {
        energy = records.reduce(0) { $0 + $1.estimatedKcal }
        hasStrength = records.contains { $0.trainingType == .strength }
        // 【UI 02｜修正】力量记录的 durationMinutes 来自有氧输入框，不能当作实测时长。
        // 与原有热量估算一致，每组按两分钟展示。原始数据、同步字段和热量公式保持原样。
        minutes = records.reduce(0) { sum, record in
            let duration = record.trainingType == .strength
                ? Double(record.sets) * 2
                : Double(record.durationMinutes)
            return sum + max(0, duration)
        }
    }

    static func week(ending date: Date, records: [TrainingRecordModel],
                     calendar: Calendar = .current) -> [(date: Date, activity: FitActivity)] {
        let lastDay = calendar.startOfDay(for: date)
        guard let firstDay = calendar.date(byAdding: .day, value: -6, to: lastDay) else { return [] }
        let grouped = Dictionary(grouping: records.filter { $0.createdAt >= firstDay }) {
            calendar.startOfDay(for: $0.createdAt)
        }
        return (0..<7).compactMap { offset in
            guard let day = calendar.date(byAdding: .day, value: offset, to: firstDay) else { return nil }
            return (day, FitActivity(records: grouped[day] ?? []))
        }
    }

    static func fraction(_ value: Double, of target: Double) -> Double {
        guard value.isFinite, target.isFinite, target > 0 else { return 0 }
        return min(max(value / target, 0), 1)
    }
}

// 【UI 02｜更新】从十二点方向顺时针绘制。空值仅显示底轨，超出刻度仍显示完整读数。
struct FitProgressRing: View {
    let value: Double
    let target: Double
    let color: Color
    var showsArrow = false
    var thickness: CGFloat = 0.15
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let progress = CGFloat(FitActivity.fraction(value, of: target))
        GeometryReader { proxy in
            let width = min(proxy.size.width, proxy.size.height) * thickness
            ZStack(alignment: .top) {
                Circle().strokeBorder(color.opacity(0.22), lineWidth: width)
                if progress > 0 {
                    Circle().inset(by: width / 2)
                        .trim(from: 0, to: progress)
                        .stroke(color, style: StrokeStyle(lineWidth: width, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                    if showsArrow && width >= 12 {
                        Image(systemName: "arrow.right")
                            .font(.system(size: width * 0.66, weight: .heavy))
                            .foregroundStyle(AppleGlassStyle.onAction)
                            .frame(height: width)
                    }
                }
            }
            .animation(reduceMotion ? nil : .easeOut(duration: 0.32), value: progress)
        }
        .aspectRatio(1, contentMode: .fit)
        .accessibilityHidden(true)
    }
}

// 【UI 02｜更新】摘要的大环和训练周历使用同一套比例。历史没有按日存储的饮水量，省略内环。
struct FitActivityRings: View {
    let activity: FitActivity
    var water: Double? = nil
    var waterTarget: Double = 0
    var showsArrows = false

    var body: some View {
        GeometryReader { proxy in
            let size = min(proxy.size.width, proxy.size.height)
            let stroke = size * 0.111
            ZStack {
                ring(activity.energy, FitActivity.energyScale, AppleGlassStyle.move, size, stroke)
                ring(activity.minutes, FitActivity.minutesScale, AppleGlassStyle.accent, size * 0.74, stroke)
                if let water {
                    ring(water, waterTarget, AppleGlassStyle.water, size * 0.48, stroke)
                }
            }
        }
        .aspectRatio(1, contentMode: .fit)
        .accessibilityHidden(true)
    }

    private func ring(_ value: Double, _ target: Double, _ color: Color, _ size: CGFloat,
                      _ stroke: CGFloat) -> some View {
        FitProgressRing(value: value, target: target, color: color,
                        showsArrow: showsArrows, thickness: stroke / max(1, size))
            .frame(width: size, height: size)
    }
}

// 【UI 02｜更新】进食和训练按本地的记录时刻分桶。同一小时的多条记录相加，空小时不补柱。
struct FitHourlyEnergy: View {
    let hours: [Double]
    let color: Color
    let label: String

    static func buckets(_ entries: [(Date, Double)], calendar: Calendar = .current) -> [Double] {
        var result = [Double](repeating: 0, count: 24)
        for (date, kcal) in entries where kcal.isFinite && kcal > 0 {
            result[calendar.component(.hour, from: date)] += kcal
        }
        return result
    }

    var body: some View {
        Chart {
            ForEach(hours.indices, id: \.self) { hour in
                if hours[hour] > 0 {
                    RectangleMark(xStart: .value("开始", Double(hour) + 0.15),
                                  xEnd: .value("结束", Double(hour) + 0.85),
                                  yStart: .value("基线", 0.0),
                                  yEnd: .value("千卡", hours[hour]))
                        .cornerRadius(4)
                        .foregroundStyle(color)
                        .accessibilityLabel(Text("\(hour) 点\(label)"))
                        .accessibilityValue(Text("\(hours[hour], specifier: "%.0f") 千卡"))
                }
            }
        }
        .chartXScale(domain: 0.0...24.0)
        .chartXAxis {
            AxisMarks(values: [0.0, 6.0, 12.0, 18.0, 24.0]) { tick in
                if let hour = tick.as(Double.self) {
                    AxisValueLabel { Text("\(Int(hour)):00") }
                }
            }
        }
        .chartYAxis {
            AxisMarks(position: .leading, values: .automatic(desiredCount: 4)) {
                AxisGridLine(stroke: StrokeStyle(lineWidth: 0.6, dash: [4, 3]))
                AxisValueLabel()
            }
        }
        .frame(height: 118)
        .accessibilityLabel(label)
    }
}

// 【UI 02｜更新】只在 Xcode 画布中演示空记录、部分进度和超出刻度，预览数据不参与正式统计。
#Preview("圆环与小时图") {
    let record = TrainingRecordModel(trainingType: .cardio, durationMinutes: 45, estimatedKcal: 468)
    let partial = FitActivity(records: [record])
    let full = FitActivity(records: [record, record])
    let hours = (0..<24).map { [8: 420.0, 12: 840.0][$0] ?? 0.0 }
    VStack(spacing: 24) {
        HStack(spacing: 14) {
            FitActivityRings(activity: FitActivity(records: []), water: 0, waterTarget: 2.5)
            FitActivityRings(activity: partial, water: 1.5, waterTarget: 2.5)
            FitActivityRings(activity: full, water: 3, waterTarget: 2.5)
        }
        FitHourlyEnergy(hours: hours, color: AppleGlassStyle.amber, label: "摄入")
    }
    .fitCard()
    .padding()
    .background(AppleGlassStyle.groupedBackground)
    .preferredColorScheme(.dark)
}
