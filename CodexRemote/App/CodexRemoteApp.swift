import SwiftUI

@main
struct CodexRemoteApp: App {
    @State private var appModel = AppModel()

    var body: some Scene {
        WindowGroup {
            RootView(appModel: appModel)
                .task {
                    await appModel.bootstrap()
                }
        }
    }
}
