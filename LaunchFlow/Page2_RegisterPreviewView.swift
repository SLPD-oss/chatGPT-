import SwiftUI

// MARK: - Page2_RegisterPreviewView (注册方式预览)

/// 【设计规范】展示三种注册方式（Apple ID / 微信 / 手机号），注册已对接后端 MySQL。
struct Page2_RegisterPreviewView: View {

    // MARK: - Callbacks

    var onContinue: () -> Void

    // 【UI 01｜修正】预览页不再把未接入的注册方式做成看似可授权的按钮，继续沿用原流程回调。
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                FitWordmark().foregroundStyle(AppleGlassStyle.accent)
                Text("账号与登录").font(.largeTitle.bold())
                VStack(alignment: .leading, spacing: 16) {
                    Label("手机号注册或登录", systemImage: "phone.fill").font(.headline)
                    Text("完成引导后，可以用手机号创建账号或登录已有账号。")
                    Divider()
                    Label("其他登录方式", systemImage: "person.crop.circle").font(.headline)
                    Text("微信、QQ 和 Apple ID 目前仅支持本地演示。")
                }
                .fitCard()
                Button("继续", action: onContinue).buttonStyle(FitPrimaryButtonStyle())
            }
            .fitPage()
        }
        .background(AppleGlassStyle.groupedBackground)
        .toolbar(.hidden, for: .navigationBar)
    }
}
