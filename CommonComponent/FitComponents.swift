import SwiftUI

// 【UI 01｜更新】统一页面留白、卡片边缘、输入框和主操作。平板横屏限制正文行宽。
extension View {
    func fitPage() -> some View {
        self.frame(maxWidth: 660, alignment: .leading)
            .padding(.horizontal, 18)
            .padding(.top, 12)
            .padding(.bottom, 28)
            .frame(maxWidth: .infinity)
            .foregroundStyle(AppleGlassStyle.textPrimary)
    }

    func fitCard(padding: CGFloat = 16) -> some View {
        let shape = RoundedRectangle(cornerRadius: AppleGlassStyle.cornerRadiusLarge, style: .continuous)
        return self.padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(AppleGlassStyle.background, in: shape)
            .overlay(shape.strokeBorder(AppleGlassStyle.textPrimary.opacity(0.055)).allowsHitTesting(false))
    }

    func fitField() -> some View {
        self.padding(.horizontal, 14).padding(.vertical, 10)
            .frame(minHeight: 48)
            .background(AppleGlassStyle.inset, in: RoundedRectangle(cornerRadius: 14))
    }

    func fitHero() -> some View {
        self.padding(20)
            .frame(maxWidth: .infinity, alignment: .leading)
            .foregroundStyle(.white)
            .background(FitTide())
            .clipShape(RoundedRectangle(cornerRadius: 26, style: .continuous))
    }
}

// 【UI 01｜更新】深色底纹仅用于首要指标。曲线按容器大小绘制，不代表趋势数据。
private struct FitTide: View {
    var body: some View {
        LinearGradient(colors: [AppleGlassStyle.ink, Color(red: 0.04, green: 0.34, blue: 0.33)],
                       startPoint: .leading, endPoint: .bottomTrailing)
            .overlay {
                Canvas { context, size in
                    let w = size.width, h = size.height
                    for i in 0..<23 {
                        let t = CGFloat(i) / 22
                        var line = Path()
                        line.move(to: CGPoint(x: w * 0.18, y: h * (1.45 - t * 0.42)))
                        line.addCurve(to: CGPoint(x: w * 1.1, y: h * (0.91 - 1.25 * t)),
                                      control1: CGPoint(x: w * 0.74, y: h * (1.2 - t * 0.15)),
                                      control2: CGPoint(x: w * 0.5, y: h * (0.12 - t * 0.6)))
                        context.stroke(line, with: .color(AppleGlassStyle.mint.opacity(0.14)), lineWidth: 0.8)
                    }
                }
            }
            .accessibilityHidden(true)
    }
}

struct FitPrimaryButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var enabled
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.headline)
            .multilineTextAlignment(.center)
            .foregroundStyle(enabled ? AppleGlassStyle.onAction : AppleGlassStyle.textSecondary)
            .padding(.horizontal, 12).padding(.vertical, 12)
            .frame(maxWidth: .infinity, minHeight: 52)
            .background(enabled ? AppleGlassStyle.action : AppleGlassStyle.textPrimary.opacity(0.08),
                        in: RoundedRectangle(cornerRadius: 16))
            .contentShape(Rectangle())
            .opacity(configuration.isPressed ? 0.82 : 1)
            .scaleEffect(configuration.isPressed && !reduceMotion ? 0.98 : 1)
            .animation(reduceMotion ? nil : .easeOut(duration: 0.14), value: configuration.isPressed)
    }
}

// 【UI 01｜更新】窄屏或辅助大字时，标题与操作、数值与控件自动改为上下排列。
struct FitRow<Leading: View, Trailing: View>: View {
    @ViewBuilder var leading: () -> Leading
    @ViewBuilder var trailing: () -> Trailing

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 8) {
                leading().fixedSize(horizontal: true, vertical: false)
                Spacer(minLength: 0)
                trailing().fixedSize(horizontal: true, vertical: false)
            }
            VStack(alignment: .leading, spacing: 6) {
                leading()
                trailing()
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct FitHeading<Actions: View>: View {
    let title: String
    @ViewBuilder var actions: () -> Actions

    var body: some View {
        FitRow {
            VStack(alignment: .leading, spacing: 5) {
                Text(Date.now, format: .dateTime.month().day().weekday(.wide).locale(Locale(identifier: "zh_CN")))
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(AppleGlassStyle.textSecondary)
                Text(title).font(.largeTitle.bold()).accessibilityAddTraits(.isHeader)
            }
        } trailing: {
            HStack(spacing: 8) { actions() }
        }
    }
}

struct FitIconButton: View {
    let title: String
    let icon: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: icon).font(.headline)
                .foregroundStyle(AppleGlassStyle.accent)
                .frame(width: 46, height: 46)
                .background(AppleGlassStyle.background, in: Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title)
    }
}

// 【UI 01｜修正】读数和进度条分开处理。零值不再绘出假进度，超过目标时保留真实数值。
struct FitMeter: View {
    let value: Double
    let target: Double
    var color: Color = AppleGlassStyle.accent
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let fraction = target > 0 ? min(max(value / target, 0), 1) : 0
        GeometryReader { geo in
            Capsule().fill(color.opacity(0.14))
                .overlay(alignment: .leading) {
                    Capsule().fill(color).frame(width: geo.size.width * CGFloat(fraction))
                }
        }
        .frame(height: 5)
        .animation(reduceMotion ? nil : .easeOut(duration: 0.22), value: fraction)
        .accessibilityHidden(true)
    }
}

struct FitRing: View {
    let icon: String
    let value: Double
    let target: Double
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ScaledMetric(relativeTo: .headline) private var diameter: CGFloat = 98

    var body: some View {
        let ratio = target > 0 ? max(value / target, 0) : 0
        ZStack {
            Circle().fill(AppleGlassStyle.ink.opacity(0.65))
            Circle().stroke(.white.opacity(0.17), lineWidth: 9)
            if ratio > 0 {
                Circle().trim(from: 0, to: CGFloat(min(ratio, 1)))
                    .stroke(AngularGradient(colors: [.teal, AppleGlassStyle.mint, .white], center: .center),
                            style: StrokeStyle(lineWidth: 9, lineCap: .round))
                    .rotationEffect(.degrees(-90))
            }
            VStack(spacing: 3) {
                Image(systemName: icon).foregroundStyle(AppleGlassStyle.mint)
                Text(target > 0 ? String(format: "%.0f%%", ratio * 100) : "—")
                    .font(.system(.headline, design: .rounded).bold())
                    .monospacedDigit().lineLimit(1).minimumScaleFactor(0.6)
            }
            .padding(10)
        }
        .frame(width: min(diameter, 156), height: min(diameter, 156))
        .padding(5)
        .animation(reduceMotion ? nil : .easeOut(duration: 0.3), value: ratio)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(target > 0 ? String(format: "占目标 %.0f%%", ratio * 100) : "暂无目标")
    }
}

// 【UI 01｜更新】加减按钮至少 44 点，达到边界时禁用；朗读时包含操作对象与步长。
struct FitStepButton: View {
    let label: String
    let plus: Bool
    var amount: String = ""
    let action: () -> Void
    @Environment(\.isEnabled) private var enabled

    var body: some View {
        Button(action: action) {
            HStack(spacing: 4) {
                Image(systemName: plus ? "plus" : "minus").font(.subheadline.bold())
                if !amount.isEmpty { Text(amount).font(.footnote.bold()) }
            }
            .foregroundStyle(plus ? AppleGlassStyle.onAction : AppleGlassStyle.accent)
            .padding(.horizontal, amount.isEmpty ? 0 : 10)
            .frame(minWidth: 44, minHeight: 44)
            .background(plus ? AppleGlassStyle.action : AppleGlassStyle.inset, in: Capsule())
            .opacity(enabled ? 1 : 0.38)
        }
        .accessibilityLabel(label)
        .buttonStyle(.plain)
    }
}

struct FitEmptyState: View {
    let icon: String
    let title: String
    let detail: String

    var body: some View {
        VStack(spacing: 9) {
            Image(systemName: icon).font(.title2)
                .foregroundStyle(AppleGlassStyle.accent)
                .frame(width: 54, height: 54)
                .background(AppleGlassStyle.accent.opacity(0.1), in: Circle())
            Text(title).font(.headline)
            Text(detail).font(.subheadline).foregroundStyle(AppleGlassStyle.textSecondary)
        }
        .multilineTextAlignment(.center)
        .frame(maxWidth: .infinity)
        .padding(.vertical, 18)
        .fitCard()
    }
}

// 【UI 01｜更新】首次启动与登录共用品牌字标，三条递增的斜线呼应连续记录。
struct FitWordmark: View {
    var body: some View {
        HStack(spacing: 8) {
            HStack(alignment: .bottom, spacing: 3) {
                ForEach(0..<3, id: \.self) { index in
                    Capsule().frame(width: 5, height: 10 + CGFloat(index) * 5)
                }
            }
            .rotationEffect(.degrees(16))
            Text("FitQuant").font(.system(.title3, design: .rounded).bold())
        }
        .accessibilityElement(children: .combine)
    }
}

// 【UI 01｜更新】两个协议使用同一阅读框架，正文随屏幕滚动。每份单独勾选，保留原协议与版本校验。
struct FitAgreementPage<Content: View>: View {
    let title: String
    let step: Int
    let onAccept: () -> Void
    @ViewBuilder var content: () -> Content
    @State private var checked = false
    @Environment(\.dynamicTypeSize) private var textSize
    @Environment(\.verticalSizeClass) private var verticalSize

    private var inlineActions: Bool {
        textSize.isAccessibilitySize || verticalSize == .compact
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                FitRow {
                    FitWordmark().foregroundStyle(AppleGlassStyle.accent)
                } trailing: {
                    Text("协议 \(step) / 2").font(.subheadline).foregroundStyle(AppleGlassStyle.textSecondary)
                }
                FitMeter(value: Double(step), target: 2)
                Text(title).font(.title.bold()).accessibilityAddTraits(.isHeader)
                content()
                if inlineActions { actions }
            }
            .fitPage()
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if !inlineActions { actions }
        }
        .background(AppleGlassStyle.groupedBackground)
        .interactiveDismissDisabled()
        .toolbar(.hidden, for: .navigationBar)
    }

    private var actions: some View {
        VStack(spacing: 8) {
            Button { checked.toggle() } label: {
                HStack {
                    Image(systemName: checked ? "checkmark.square.fill" : "square")
                        .font(.title3).foregroundStyle(AppleGlassStyle.accent)
                    Text("我已仔细阅读并同意以上全部条款")
                        .font(.subheadline).foregroundStyle(AppleGlassStyle.textPrimary)
                }
                .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityValue(checked ? "已勾选" : "未勾选")
            Button("同意并继续", action: onAccept)
                .buttonStyle(FitPrimaryButtonStyle())
                .disabled(!checked)
        }
        .frame(maxWidth: 660)
        .padding(.horizontal, 18).padding(.vertical, 12)
        .frame(maxWidth: .infinity)
        .background(AppleGlassStyle.background)
    }
}
