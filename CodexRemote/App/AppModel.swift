import Foundation
import Observation

@MainActor
@Observable
final class AppModel {
    var bridgeURLInput = ""
    var bridgeTokenInput = ""
    var readOnlyMode = false
    var approvalNotificationsEnabled = true
    var biometricLockEnabled = false
    var warningMessage: String?
    var errorMessage: String?
    var isBusy = false

    var controller: BridgeController?

    private let settingsStore = BridgeSettingsStore()
    private let notificationManager = ApprovalNotificationManager()
    private let biometricAuthManager = BiometricAuthManager()
    private var didBootstrap = false
    private var biometricUnlockUntil: Date?

    func bootstrap() async {
        guard !didBootstrap else { return }
        didBootstrap = true

        readOnlyMode = settingsStore.loadReadOnlyMode()
        approvalNotificationsEnabled = settingsStore.loadApprovalNotificationsEnabled()
        biometricLockEnabled = settingsStore.loadBiometricLockEnabled()

        guard let config = settingsStore.loadConfig() else {
            return
        }

        bridgeURLInput = config.baseURL.absoluteString
        bridgeTokenInput = config.token

        await connect(saveOnSuccess: false)
    }

    func connect(saveOnSuccess: Bool = true) async {
        errorMessage = nil
        warningMessage = nil

        let trimmedToken = bridgeTokenInput.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedToken.isEmpty else {
            errorMessage = "Bridge token is required."
            return
        }

        guard let normalizedURL = BridgeURL.normalize(bridgeURLInput) else {
            errorMessage = "Enter a valid bridge URL, for example http://100.64.0.10:8787"
            return
        }

        if normalizedURL.scheme == "http", let host = normalizedURL.host, !BridgeURL.isLikelyPrivateNetworkHost(host) {
            warningMessage = "This is HTTP on a non-private host. Use Tailscale/private LAN only."
        }

        // Fast HTTP preflight to distinguish unreachable network from RPC/auth issues.
        do {
            try await probeBridgeHealth(baseURL: normalizedURL)
        } catch {
            errorMessage = normalizedPreflightError(error: error, bridgeURL: normalizedURL)
            return
        }

        let config = BridgeConfig(baseURL: normalizedURL, token: trimmedToken)
        let controller = BridgeController(
            config: config,
            readOnlyMode: readOnlyMode,
            onApprovalRequested: { [weak self] approval in
                guard let self else { return }
                Task {
                    await self.handleApprovalRequested(approval)
                }
            },
            onApprovalResolved: { [weak self] approvalID in
                guard let self else { return }
                Task {
                    await self.notificationManager.markApprovalResolved(id: approvalID)
                }
            }
        )

        isBusy = true
        await controller.connect()
        isBusy = false

        switch controller.connectionState {
        case .connected:
            self.controller = controller
            if saveOnSuccess {
                do {
                    try settingsStore.saveConfig(config)
                } catch {
                    warningMessage = "Connected, but failed to save secure settings: \(error.localizedDescription)"
                }
            }
        case .failed(let message):
            errorMessage = normalizedConnectionError(message: message, bridgeURL: normalizedURL)
        default:
            errorMessage = "Connection failed."
        }
    }

    func disconnectAndForget() async {
        if let controller {
            await controller.disconnect()
        }

        self.controller = nil
        settingsStore.clearConfig()
        bridgeTokenInput = ""
        errorMessage = nil
        warningMessage = nil
    }

    func disconnectKeepSettings() async {
        if let controller {
            await controller.disconnect()
        }
        self.controller = nil
    }

    func setReadOnlyMode(_ enabled: Bool) {
        readOnlyMode = enabled
        settingsStore.saveReadOnlyMode(enabled)
        controller?.readOnlyMode = enabled
    }

    func setApprovalNotificationsEnabled(_ enabled: Bool) async {
        if enabled {
            let granted = await notificationManager.requestAuthorizationIfNeeded()
            if !granted {
                warningMessage = "Notifications are disabled at the system level."
                approvalNotificationsEnabled = false
                settingsStore.saveApprovalNotificationsEnabled(false)
                return
            }
        }

        approvalNotificationsEnabled = enabled
        settingsStore.saveApprovalNotificationsEnabled(enabled)
    }

    func setBiometricLockEnabled(_ enabled: Bool) async {
        if enabled {
            let supported = await biometricAuthManager.isSupported()
            guard supported else {
                warningMessage = "Face ID/Passcode authentication is not available on this device."
                biometricLockEnabled = false
                settingsStore.saveBiometricLockEnabled(false)
                return
            }

            let granted = await biometricAuthManager.authenticate(
                reason: "Enable biometric protection for Codex remote actions."
            )
            guard granted else {
                warningMessage = "Biometric check cancelled. Face ID lock remains off."
                biometricLockEnabled = false
                settingsStore.saveBiometricLockEnabled(false)
                return
            }
        }

        biometricLockEnabled = enabled
        settingsStore.saveBiometricLockEnabled(enabled)

        if !enabled {
            biometricUnlockUntil = nil
        }
    }

    func authorizeSensitiveAction(reason: String) async -> Bool {
        guard biometricLockEnabled else { return true }

        if let unlockUntil = biometricUnlockUntil, unlockUntil > Date() {
            return true
        }

        let granted = await biometricAuthManager.authenticate(reason: reason)
        if granted {
            biometricUnlockUntil = Date().addingTimeInterval(30)
            return true
        }

        errorMessage = "Face ID/Passcode authentication failed or was cancelled."
        return false
    }

    private func handleApprovalRequested(_ approval: PendingApproval) async {
        guard approvalNotificationsEnabled else { return }
        await notificationManager.notifyApprovalRequested(approval)
    }

    private func probeBridgeHealth(baseURL: URL) async throws {
        var healthURL = baseURL
        if healthURL.path.isEmpty || healthURL.path == "/" {
            healthURL.append(path: "health")
        } else {
            healthURL.append(path: "health")
        }

        var request = URLRequest(url: healthURL)
        request.httpMethod = "GET"
        request.timeoutInterval = 6

        let configuration = URLSessionConfiguration.default
        configuration.timeoutIntervalForRequest = 6
        configuration.timeoutIntervalForResource = 10
        let session = URLSession(configuration: configuration)

        let (_, response) = try await session.data(for: request)
        guard let httpResponse = response as? HTTPURLResponse else {
            throw URLError(.badServerResponse)
        }
        guard (200...299).contains(httpResponse.statusCode) else {
            throw URLError(.badServerResponse)
        }
    }

    private func normalizedPreflightError(error: Error, bridgeURL: URL) -> String {
        let nsError = error as NSError
        let host = bridgeURL.host ?? "bridge host"
        if nsError.domain == NSURLErrorDomain {
            switch nsError.code {
            case NSURLErrorTimedOut, NSURLErrorCannotConnectToHost, NSURLErrorNetworkConnectionLost, NSURLErrorNotConnectedToInternet:
                return "Cannot reach \(host). Your iPhone cannot reach your Mac on this network (common on guest/campus Wi-Fi). Use the same non-isolated Wi-Fi or Tailscale."
            case NSURLErrorCannotFindHost:
                return "Cannot resolve \(host). Check Bridge URL or use a direct IP address."
            default:
                break
            }
        }

        let lowered = error.localizedDescription.lowercased()
        if lowered.contains("timed out") {
            return "Cannot reach \(host). Your iPhone cannot reach your Mac on this network. Use the same non-isolated Wi-Fi or Tailscale."
        }
        return "Bridge preflight failed: \(error.localizedDescription)"
    }

    private func normalizedConnectionError(message: String, bridgeURL: URL) -> String {
        let lowered = message.lowercased()
        if lowered.contains("timed out") {
            let host = bridgeURL.host ?? "bridge host"
            return "Connection timed out to \(host). Your Mac IP may have changed. Update Bridge URL to your Mac's current address on the same network, then reconnect."
        }
        return message
    }
}
