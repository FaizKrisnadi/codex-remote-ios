import Foundation

struct BridgeSettingsStore {
    private let defaults: UserDefaults
    private let keychainService: String
    private let tokenAccount: String
    private let saveSecret: (String, String, String) throws -> Void
    private let loadSecret: (String, String) -> String?
    private let deleteSecret: (String, String) -> Void

    private enum Keys {
        static let baseURL = "bridge.baseURL"
        static let readOnlyMode = "bridge.readOnlyMode"
        static let approvalNotificationsEnabled = "bridge.approvalNotificationsEnabled"
        static let biometricLockEnabled = "bridge.biometricLockEnabled"
    }

    init(
        defaults: UserDefaults = .standard,
        keychainService: String = "com.example.codexremote.bridge",
        tokenAccount: String = "bridge-token",
        saveSecret: @escaping (String, String, String) throws -> Void = KeychainStore.save,
        loadSecret: @escaping (String, String) -> String? = KeychainStore.load,
        deleteSecret: @escaping (String, String) -> Void = KeychainStore.delete
    ) {
        self.defaults = defaults
        self.keychainService = keychainService
        self.tokenAccount = tokenAccount
        self.saveSecret = saveSecret
        self.loadSecret = loadSecret
        self.deleteSecret = deleteSecret
    }

    func loadConfig() -> BridgeConfig? {
        guard let rawURL = defaults.string(forKey: Keys.baseURL),
              let url = BridgeURL.normalize(rawURL),
              let token = loadSecret(keychainService, tokenAccount),
              !token.isEmpty else {
            return nil
        }

        return BridgeConfig(baseURL: url, token: token)
    }

    func saveConfig(_ config: BridgeConfig) throws {
        // Persist token to Keychain first so UserDefaults is never left pointing
        // to a new bridge URL if Keychain persistence fails.
        try saveSecret(config.token, keychainService, tokenAccount)
        defaults.set(config.baseURL.absoluteString, forKey: Keys.baseURL)
    }

    func clearConfig() {
        defaults.removeObject(forKey: Keys.baseURL)
        deleteSecret(keychainService, tokenAccount)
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
