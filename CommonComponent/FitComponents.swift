import SwiftUI

// 【UI 01｜更新】统一页面留白、卡片边缘、输入框和主操作。平板横屏限制正文行宽。
extension View {
    func fitPage() -> some View {
        self.frame(maxWidth: 660, alignment: .leading)
            .padding(.horizontal, 16)
            .padding(.top, 10)
            .padding(.bottom, 28)
            .frame(maxWidth: .infinity)
            .foregroundStyle(AppleGlassStyle.textPrimary)
    }

    func fitCard(padding: CGFloat = 16) -> some View {
        let shape = RoundedRectangle(cornerRadius: AppleGlassStyle.cornerRadiusLarge, style: .continuous)
        return self.padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(AppleGlassStyle.background, in: shape)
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
            // 【UI 02｜更新】登录和引导保留深底品牌区，强调色与圆环一致。
            .background(LinearGradient(colors: [AppleGlassStyle.ink, Color(white: 0.16)],
                                       startPoint: .topLeading, endPoint: .bottomTrailing))
            .environment(\.colorScheme, .dark)
            .clipShape(RoundedRectangle(cornerRadius: 26, style: .continuous))
    }
}

// 【UI 02｜更新】整行主操作改用胶囊按钮，饮水确认可指定与内环相同的颜色。
struct FitPrimaryButtonStyle: ButtonStyle {
    var fill: Color = AppleGlassStyle.action
    @Environment(\.isEnabled) private var enabled
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.headline)
            .multilineTextAlignment(.center)
            .foregroundStyle(enabled ? AppleGlassStyle.onAction : AppleGlassStyle.textSecondary)
            .padding(.horizontal, 12).padding(.vertical, 12)
            .frame(maxWidth: .infinity, minHeight: 52)
            .background(enabled ? fill : AppleGlassStyle.textPrimary.opacity(0.08), in: Capsule())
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

// 【UI 02｜更新】日期只放在按日汇总的页面。训练页的七日条直接显示日期。
struct FitHeading<Actions: View>: View {
    let title: String
    var date: Date? = Date()
    @ViewBuilder var actions: () -> Actions

    var body: some View {
        FitRow {
            VStack(alignment: .leading, spacing: 5) {
                if let date {
                    Text(date, format: .dateTime.month().day().weekday(.wide).locale(Locale(identifier: "zh_CN")))
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(AppleGlassStyle.textSecondary)
                }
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
    var filled = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: icon).font(.title3.bold())
                .foregroundStyle(filled ? AppleGlassStyle.onAction : AppleGlassStyle.accent)
                .frame(width: 44, height: 44)
                .background(filled ? AppleGlassStyle.action : Color.clear, in: Circle())
                .contentShape(Circle())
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

// 【UI 02｜更新】摘要和个人页共用字标，补剂、药品及动作使用统一尺寸的分类图标。
struct FitMonogram: View {
    var body: some View {
        Text("FQ").font(.system(.headline, design: .rounded).weight(.heavy))
            .foregroundStyle(AppleGlassStyle.accent)
            .lineLimit(1).minimumScaleFactor(0.5)
            .frame(width: 48, height: 48)
            .background(AppleGlassStyle.background, in: Circle())
    }
}

struct FitBadge: View {
    let icon: String
    let color: Color

    var body: some View {
        Image(systemName: icon)
            .font(.system(size: 19, weight: .semibold))
            .foregroundStyle(AppleGlassStyle.onAction)
            .frame(width: 40, height: 40)
            .background(color, in: Circle())
            .accessibilityHidden(true)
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
        .padding(.horizontal, 16).padding(.vertical, 12)
        .frame(maxWidth: .infinity)
        .background(AppleGlassStyle.background)
    }
}
