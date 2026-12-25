import SwiftUI

// MARK: - FitQuantApp
// App entry point.

@main
struct FitQuantApp: App {
    @StateObject private var globalVM = GlobalViewManager.shared
    // 【修复肌酸饮水单次同步BUG｜改动业务：注入全局肌酸单例为环境对象，补剂页+饮食页均可通过@EnvironmentObject访问】
    @StateObject private var creatineManager = GlobalCreatineManager.shared
    // 【UI 02｜更新】未选择过外观时默认深色。已有用户仍读取原来的深浅色选择。
    @AppStorage("darkModeEnabled") private var darkModeEnabled: Bool = true

    var body: some Scene {
        WindowGroup {
            RootView()
                // 【UI 01｜更新】登录、协议页、表单与主标签共用交互强调色。
                .tint(AppleGlassStyle.accent)
                .environmentObject(globalVM)
                .environmentObject(creatineManager)  // 全局肌酸环境对象注入
                .preferredColorScheme(darkModeEnabled ? .dark : .light)
        }
    }
}
