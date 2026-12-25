import SwiftUI
import UIKit

// 【UI 02｜更新】健身风格以纯黑和石墨灰区分层级，浅色外观单独提高强调色的对比度。
// 按钮前景色随背景一起切换，避免荧光色上的白字难以辨认。
enum AppleGlassStyle {
    private static func adaptive(_ light: UInt32, _ dark: UInt32) -> Color {
        Color(uiColor: UIColor { traits in
            let rgb = traits.userInterfaceStyle == .dark ? dark : light
            return UIColor(red: CGFloat(rgb >> 16) / 255,
                           green: CGFloat((rgb >> 8) & 255) / 255,
                           blue: CGFloat(rgb & 255) / 255, alpha: 1)
        })
    }

    static let groupedBackground = adaptive(0xF2F2F7, 0x000000)
    static let background = adaptive(0xFFFFFF, 0x171719)
    static let inset = adaptive(0xEDEDF2, 0x2A2A2D)
    static let textPrimary = adaptive(0x121214, 0xFFFFFF)
    static let textSecondary = adaptive(0x52525B, 0xC1C1C6)
    static let textTertiary = adaptive(0x62626A, 0xA5A5AE)
    static let accent = adaptive(0x426A00, 0xC0FA2B)
    static let action = accent
    static let onAction = adaptive(0xFFFFFF, 0x080A02)
    static let move = adaptive(0xC61653, 0xFF3277)
    static let water = adaptive(0x006E79, 0x00E4EF)
    static let mint = adaptive(0x007653, 0x4FE6B0)
    static let amber = adaptive(0xA04F00, 0xFFA20A)
    static let ocean = adaptive(0x225EAC, 0x66B7FF)
    static let iris = adaptive(0x6743AA, 0xC298FF)
    static let ink = Color(red: 0.07, green: 0.07, blue: 0.08)

    static let ultraThin = inset
    static let thin = background
    static let standard = background
    static let thick: Material = .thickMaterial
    static let ultraThick: Material = .ultraThickMaterial

    static let spacingXS: CGFloat = 8
    static let spacingSM: CGFloat = 16
    static let spacingMD: CGFloat = 24
    static let spacingLG: CGFloat = 32
    static let cornerRadiusSmall: CGFloat = 12
    static let cornerRadiusMedium: CGFloat = 16
    static let cornerRadiusLarge: CGFloat = 22
}
