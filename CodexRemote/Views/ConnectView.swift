import SwiftUI

struct ConnectView: View {
    @Bindable var appModel: AppModel
    @State private var hideToken = true

    var body: some View {
        NavigationStack {
            Form {
                Section("Bridge") {
                    TextField("http://100.64.0.10:8787", text: $appModel.bridgeURLInput)
                        .autocorrectionDisabled()

                    HStack {
                        Group {
                            if hideToken {
                                SecureField("Bridge token", text: $appModel.bridgeTokenInput)
                            } else {
                                TextField("Bridge token", text: $appModel.bridgeTokenInput)
                                    .autocorrectionDisabled()
                            }
                        }

                        Button(hideToken ? "Show" : "Hide") {
                            hideToken.toggle()
                        }
                        .buttonStyle(.borderless)
                    }
                }

                Section("Security Notes") {
                    Label("Use Tailscale or private LAN only", systemImage: "lock.shield")
                    Label("Do not port-forward bridge port", systemImage: "wifi.exclamationmark")
                    Label("Header auth only; no query-token fallback", systemImage: "key")
                }

                if let warning = appModel.warningMessage {
                    Section {
                        Text(warning)
                            .foregroundStyle(.orange)
                    }
                }

                if let error = appModel.errorMessage {
                    Section {
                        Text(error)
                            .foregroundStyle(.red)
                    }
                }

                Section {
                    Button {
                        Task {
                            await appModel.connect()
                        }
                    } label: {
                        if appModel.isBusy {
                            HStack {
                                ProgressView()
                                Text("Connecting...")
                            }
                        } else {
                            Text("Connect")
                        }
                    }
                    .disabled(appModel.isBusy)
                }
            }
            .navigationTitle("Codex Remote")
        }
    }
}
