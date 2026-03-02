import Foundation

struct BridgeSettingsStore {
    private let defaults: UserDefaults
    private let keychainService = "com.example.codexremote.bridge"
    private let tokenAccount = "bridge-token"

    private enum Keys {
        static let baseURL = "bridge.baseURL"
        static let readOnlyMode = "bridge.readOnlyMode"
        static let approvalNotificationsEnabled = "bridge.approvalNotificationsEnabled"
        static let biometricLockEnabled = "bridge.biometricLockEnabled"
    }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    func loadConfig() -> BridgeConfig? {
        guard let rawURL = defaults.string(forKey: Keys.baseURL),
              let url = BridgeURL.normalize(rawURL),
              let token = KeychainStore.load(service: keychainService, account: tokenAccount),
              !token.isEmpty else {
            return nil
        }

        return BridgeConfig(baseURL: url, token: token)
    }

    func saveConfig(_ config: BridgeConfig) throws {
        defaults.set(config.baseURL.absoluteString, forKey: Keys.baseURL)
        try KeychainStore.save(config.token, service: keychainService, account: tokenAccount)
    }

    func clearConfig() {
        defaults.removeObject(forKey: Keys.baseURL)
        KeychainStore.delete(service: keychainService, account: tokenAccount)
    }

    func loadReadOnlyMode() -> Bool {
        defaults.object(forKey: Keys.readOnlyMode) as? Bool ?? false
    }

    func saveReadOnlyMode(_ enabled: Bool) {
        defaults.set(enabled, forKey: Keys.readOnlyMode)
    }

    func loadApprovalNotificationsEnabled() -> Bool {
        defaults.object(forKey: Keys.approvalNotificationsEnabled) as? Bool ?? true
    }

    func saveApprovalNotificationsEnabled(_ enabled: Bool) {
        defaults.set(enabled, forKey: Keys.approvalNotificationsEnabled)
    }

    func loadBiometricLockEnabled() -> Bool {
        defaults.object(forKey: Keys.biometricLockEnabled) as? Bool ?? false
    }

    func saveBiometricLockEnabled(_ enabled: Bool) {
        defaults.set(enabled, forKey: Keys.biometricLockEnabled)
    }
}
