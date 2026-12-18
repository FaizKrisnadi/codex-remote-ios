import XCTest
@testable import CodexRemote

final class BridgeControllerTests: XCTestCase {
    func testExtractAssistantDeltaPreservesSpacesAndNewlines() {
        XCTAssertEqual(
            BridgeController.extractAssistantDelta(from: .object(["delta": .string(" ")])),
            " "
        )
        XCTAssertEqual(
            BridgeController.extractAssistantDelta(from: .object(["delta": .string("\n")])),
            "\n"
        )
        XCTAssertEqual(
            BridgeController.extractAssistantDelta(from: .object(["delta": .string(" world")])),
            " world"
        )
        XCTAssertEqual(
            BridgeController.extractAssistantDelta(from: .object(["text": .string("hello ")])),
            "hello "
        )
        XCTAssertEqual(
            BridgeController.extractAssistantDelta(from: .object([
                "delta": .string(""),
                "text": .string("  indented")
            ])),
            "  indented"
        )
    }

    func testExtractAssistantDeltaSkipsFallbackWhenExplicitDeltaFieldIsEmpty() {
        let params: RPCValue = .object([
            "delta": .string(""),
            "content": .array([
                .object(["type": .string("text"), "text": .string("full message")])
            ])
        ])
        XCTAssertNil(BridgeController.extractAssistantDelta(from: params))

        let noDeltaField: RPCValue = .object([
            "content": .array([
                .object(["type": .string("text"), "text": .string("fallback text")])
            ])
        ])
        XCTAssertEqual(BridgeController.extractAssistantDelta(from: noDeltaField), "fallback text")
    }

    @MainActor
    func testAppendAssistantDeltaConcatenatesTokensWithWhitespace() throws {
        let url = try XCTUnwrap(BridgeURL.normalize("http://100.64.0.10:8787"))
        let controller = BridgeController(config: BridgeConfig(baseURL: url, token: "sample"))

        controller.appendAssistantDelta(threadID: "t-1", delta: "Hello")
        controller.appendAssistantDelta(threadID: "t-1", delta: " ")
        controller.appendAssistantDelta(threadID: "t-1", delta: "world")
        controller.appendAssistantDelta(threadID: "t-1", delta: "\n")
        controller.appendAssistantDelta(threadID: "t-1", delta: "next line")

        XCTAssertEqual(controller.threadDetails["t-1"]?.messages.count, 1)
        XCTAssertEqual(controller.threadDetails["t-1"]?.messages.first?.content, "Hello world\nnext line")
    }

    @MainActor
    func testSetFocusedThreadClearsStaleErrorMessage() throws {
        let url = try XCTUnwrap(BridgeURL.normalize("http://100.64.0.10:8787"))
        let controller = BridgeController(config: BridgeConfig(baseURL: url, token: "sample"))

        controller.setFocusedThread("thread-a")
        controller.errorMessage = "Thread A error"
        controller.setFocusedThread("thread-b")

        XCTAssertNil(controller.errorMessage)
    }

    func testSettingsStoreDoesNotPersistURLWhenKeychainSaveFails() throws {
        let suiteName = "codex-remote-tests-\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }

        enum SimulatedKeychainError: Error { case locked }

        let initialURL = try XCTUnwrap(BridgeURL.normalize("http://100.64.0.10:8787"))
        let updatedURL = try XCTUnwrap(BridgeURL.normalize("http://100.64.0.20:8787"))

        var storedSecret: String?
        let store = BridgeSettingsStore(
            defaults: defaults,
            saveSecret: { secret, _, _ in
                if secret == "fail-save" {
                    throw SimulatedKeychainError.locked
                }
                storedSecret = secret
            },
            loadSecret: { _, _ in storedSecret },
            deleteSecret: { _, _ in storedSecret = nil }
        )

        try store.saveConfig(BridgeConfig(baseURL: initialURL, token: "valid-1"))
        XCTAssertEqual(store.loadConfig()?.baseURL, initialURL)

        XCTAssertThrowsError(
            try store.saveConfig(BridgeConfig(baseURL: updatedURL, token: "fail-save"))
        )

        // Base URL must remain unchanged when secret persistence throws.
        XCTAssertEqual(store.loadConfig()?.baseURL, initialURL)
        XCTAssertEqual(store.loadConfig()?.token, "valid-1")
    }

    @MainActor
    func testAppModelBlocksCleartextPublicHost() async {
        let appModel = AppModel()
        appModel.bridgeURLInput = "http://100.attacker.com:8787"
        appModel.bridgeTokenInput = "sample"

        await appModel.connect(saveOnSuccess: false)

        XCTAssertNil(appModel.controller)
        XCTAssertNotNil(appModel.errorMessage)
        XCTAssertTrue(appModel.errorMessage?.lowercased().contains("blocked") == true)
    }

    func testRPCWebSocketClientRejectsCleartextPublicHost() async throws {
        let publicURL = try XCTUnwrap(BridgeURL.normalize("http://example.com:8787"))
        let client = RPCWebSocketClient(baseURL: publicURL, token: "sample")

        do {
            try await client.connect()
            XCTFail("Expected insecurePublicTransport error")
        } catch let error as RPCWebSocketClient.ClientError {
            XCTAssertEqual(error, .insecurePublicTransport)
        }
    }
}
