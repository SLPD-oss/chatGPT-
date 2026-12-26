import SwiftUI

// MARK: - Page1b_AppleAgreementView (Apple 平台合规及隐私协议)

/// 【合规红线：苹果政策协议勾选】
/// 全屏展示 Apple 平台合规文件，用户必须勾选复选框后方可继续。
struct Page1b_AppleAgreementView: View {

    // MARK: - State

    /// 持久化存储 Apple 政策协议已读状态
    @AppStorage("agreedApplePolicy") private var agreedApplePolicy: Bool = false
    /// 【合规整改｜协议版本化】记录用户确认的 Apple 协议版本号（与 RootView.agreementVersion 比对）
    @AppStorage("agreedApplePolicyVersion") private var agreedApplePolicyVersion: String = ""

    // MARK: - Callbacks

    var onContinue: () -> Void

    // MARK: - Body

    var body: some View {
        // 【UI 01｜更新】正文和确认逻辑不变，阅读进度与大字排版由共用组件处理。
        FitAgreementPage(title: "Apple 平台合规及隐私协议", step: 2, onAccept: {
            agreedApplePolicy = true
            agreedApplePolicyVersion = RootView.agreementVersion
            onContinue()
        }) {
            // MARK: App Store 1.4.1

            sectionCard(title: "App Store 审核准则 1.4.1") {
                Text("根据 App Store 审核准则第 1.4.1 条，所有提供医疗或健康相关建议的应用程序必须包含免责声明，明确告知用户该应用不能替代专业医疗诊断、治疗或处方。本应用严格遵守此规定。")
                    .font(.subheadline)
                    .foregroundStyle(AppleGlassStyle.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            // MARK: Privacy Policy

            sectionCard(title: "隐私政策与数据保护") {
                VStack(alignment: .leading, spacing: 8) {
                    // 【可靠性 03｜修正】如实说明数据范围、重试时机和模拟数据界限。
                    privacyBullet("注册登录使用手机号和密码，昵称、训练身份用于个人档案。身体测量、训练、饮食和用药记录会发送到应用服务器，用于保存和跨设备读取。药名用于规则匹配。")
                    privacyBullet("体重历程、单独记录的饮水和每日补剂摄入保存在本机。联网不代表备份完成，未确认的变更可能仅保存在本机。请在网络恢复后重新进入相应页面重试。")
                    privacyBullet("用药、睡眠和心率属于敏感信息。训练页的心率演示只使用模拟值，不采集传感器数据。睡眠页按账号读取服务器记录，没有足够数据时不提供个人分级。")
                }
            }

            // MARK: HealthKit

            sectionCard(title: "HealthKit 声明") {
                VStack(alignment: .leading, spacing: 8) {
                    // 【合规整改｜HealthKit 声明修正】代码核实未集成 HKHealthStore，原"可能请求访问 HealthKit"与实现不符，改为如实声明
                    privacyBullet("本应用当前版本未接入 Apple HealthKit，不读取或写入任何健康数据到 Apple 健康 App。若未来版本接入 HealthKit，将提前更新本政策并取得您的单独授权。")
                }
            }

            // MARK: User Rights

            sectionCard(title: "用户权利") {
                VStack(alignment: .leading, spacing: 8) {
                    privacyBullet("您可以在相应页面查看或删除训练、饮食与用药记录。单条删除会保留账号和记录标识，用于阻止旧数据重新同步。")
                    privacyBullet("在「我的」中退出登录可停止使用并重置本机协议选择。退出保留已保存的记录。注销账号会删除服务器中的账号、会话和相关记录，收到确认后清理本机该账号的数据。其他设备的本地副本需在相应设备上清理。")
                }
            }
        }
    }

    // MARK: - View Components

    @ViewBuilder
    private func sectionCard(title: String, @ViewBuilder content: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: AppleGlassStyle.spacingSM) {
            Text(title)
                .font(.headline)
                .foregroundStyle(AppleGlassStyle.textPrimary)

            content()
        }
        .lineSpacing(4)
        .fitCard()
    }

    @ViewBuilder
    private func privacyBullet(_ text: String) -> some View {
        HStack(alignment: .top, spacing: AppleGlassStyle.spacingXS) {
            Text("•")
                .foregroundStyle(AppleGlassStyle.accent)
            Text(text)
                .font(.subheadline)
                .foregroundStyle(AppleGlassStyle.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}
