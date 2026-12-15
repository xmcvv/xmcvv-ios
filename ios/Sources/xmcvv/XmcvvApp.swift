import SwiftUI

@main
struct XmcvvApp: App {
    @StateObject private var model = AppModel()

    var body: some Scene {
        WindowGroup {
            RootView(model: model)
                .preferredColorScheme(.dark)
        }
    }
}

/// 三态路由：登录 / 门禁 / 主界面。
struct RootView: View {
    @ObservedObject var model: AppModel

    var body: some View {
        switch model.phase {
        case .login:
            LoginView(model: model)
        case .locked:
            GateView(model: model)
        case .ready:
            DeviceListView(model: model)
        }
    }
}
