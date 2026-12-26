import SwiftUI

// MARK: - Page2_RegisterPreviewView (注册方式预览)

/// 【可靠性 03｜修正】仅展示已接入的手机号登录，说明何时需要联网。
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
                    Label("账号保护", systemImage: "lock.shield.fill").font(.headline)
                    Text("注册和登录时需要联网。登录过期后，请重新登录自己的账号。")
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
