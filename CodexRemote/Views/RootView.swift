import SwiftUI

struct RootView: View {
    @Bindable var appModel: AppModel

    var body: some View {
        Group {
            if let controller = appModel.controller {
                ConnectedShellView(appModel: appModel, controller: controller)
            } else {
                ConnectView(appModel: appModel)
            }
        }
    }
}

private struct ConnectedShellView: View {
    @Bindable var appModel: AppModel
    @Bindable var controller: BridgeController

    var body: some View {
        TabView {
            ThreadListView(
                appModel: appModel,
                controller: controller,
                readOnlyMode: appModel.readOnlyMode
            )
                .tabItem {
                    Label("Threads", systemImage: "text.bubble")
                }

            ApprovalsView(
                appModel: appModel,
                controller: controller,
                readOnlyMode: appModel.readOnlyMode
            )
                .tabItem {
                    Label("Approvals", systemImage: "checkmark.shield")
                }

            SessionView(appModel: appModel, controller: controller)
                .tabItem {
                    Label("Session", systemImage: "gearshape")
                }
        }
    }
}
