import SwiftUI
import UIKit

// 【UI 01｜更新】沿用原有样式入口。取自 App 图标的墨青和松石色，区分页面、内容和输入区。
// 旧页面仍可使用原材质名称；浮层保留系统材质，正文使用不透明底色，避免多层模糊降低可读性。
enum AppleGlassStyle {
    private static func adaptive(_ light: UInt32, _ dark: UInt32) -> Color {
        Color(uiColor: UIColor { traits in
            let rgb = traits.userInterfaceStyle == .dark ? dark : light
            return UIColor(red: CGFloat(rgb >> 16) / 255,
                           green: CGFloat((rgb >> 8) & 255) / 255,
                           blue: CGFloat(rgb & 255) / 255, alpha: 1)
        })
    }

    static let groupedBackground = adaptive(0xF3F6F5, 0x0C1516)
    static let background = adaptive(0xFFFFFF, 0x172426)
    static let inset = adaptive(0xEFF4F3, 0x223436)
    static let textPrimary = adaptive(0x112F32, 0xF0F8F6)
    static let textSecondary = adaptive(0x506568, 0xB7CCCA)
    static let textTertiary = adaptive(0x5A7072, 0xA1B8B6)
    static let accent = adaptive(0x006D63, 0x79E6C6)
    static let action = adaptive(0x006D63, 0x85EBCD)
    static let onAction = adaptive(0xFFFFFF, 0x082E2C)
    static let ink = Color(red: 0.035, green: 0.18, blue: 0.20)
    static let mint = Color(red: 0.52, green: 0.94, blue: 0.79)
    static let ocean = adaptive(0x2469AA, 0x8BC3FF)
    static let amber = adaptive(0xA4530B, 0xFFBB75)
    static let iris = adaptive(0x7358AC, 0xC6B0FF)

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
