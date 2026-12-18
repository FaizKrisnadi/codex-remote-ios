import XCTest
@testable import CodexRemote

final class BridgeURLTests: XCTestCase {
    func testNormalizeDefaultsPrivateHostToHTTPAndPublicHostToHTTPS() {
        XCTAssertEqual(
            BridgeURL.normalize("100.64.0.10:8787")?.absoluteString,
            "http://100.64.0.10:8787"
        )
        XCTAssertEqual(
            BridgeURL.normalize("localhost:8787")?.absoluteString,
            "http://localhost:8787"
        )
        XCTAssertEqual(
            BridgeURL.normalize("my-mac.local:8787")?.absoluteString,
            "http://my-mac.local:8787"
        )
        XCTAssertEqual(
            BridgeURL.normalize("bridge.example.com:8787")?.absoluteString,
            "https://bridge.example.com:8787"
        )
        XCTAssertEqual(
            BridgeURL.normalize("100.attacker.com:8787")?.absoluteString,
            "https://100.attacker.com:8787"
        )
    }

    func testNormalizeMapsWebSocketSchemesAndStripsPathQueryFragment() {
        XCTAssertEqual(
            BridgeURL.normalize("ws://100.64.0.10:8787/rpc?foo=bar#frag")?.absoluteString,
            "http://100.64.0.10:8787"
        )
        XCTAssertEqual(
            BridgeURL.normalize("wss://bridge.example.com/rpc?x=1")?.absoluteString,
            "https://bridge.example.com"
        )
        XCTAssertNil(BridgeURL.normalize("ftp://100.64.0.10:8787"))
        XCTAssertNil(BridgeURL.normalize("http://user:pass@100.64.0.10:8787"))
        XCTAssertNil(BridgeURL.normalize("   "))
    }

    func testWebSocketURLConversion() throws {
        let httpURL = try XCTUnwrap(BridgeURL.normalize("http://100.64.0.10:8787"))
        XCTAssertEqual(BridgeURL.webSocketURL(from: httpURL).absoluteString, "ws://100.64.0.10:8787/rpc")

        let httpsURL = try XCTUnwrap(BridgeURL.normalize("https://bridge.example.com"))
        XCTAssertEqual(BridgeURL.webSocketURL(from: httpsURL).absoluteString, "wss://bridge.example.com/rpc")
    }

    func testPrivateNetworkHostDetectionCoversIPv4IPv6AndRejectsSpoofed100Domains() {
        // Loopback & local
        XCTAssertTrue(BridgeURL.isLikelyPrivateNetworkHost("localhost"))
        XCTAssertTrue(BridgeURL.isLikelyPrivateNetworkHost("LOCALHOST."))
        XCTAssertTrue(BridgeURL.isLikelyPrivateNetworkHost("127.0.0.1"))
        XCTAssertTrue(BridgeURL.isLikelyPrivateNetworkHost("127.10.20.30"))
        XCTAssertTrue(BridgeURL.isLikelyPrivateNetworkHost("::1"))
        XCTAssertTrue(BridgeURL.isLikelyPrivateNetworkHost("[::1]"))
        XCTAssertTrue(BridgeURL.isLikelyPrivateNetworkHost("workstation.local"))

        // RFC1918, link-local, Tailscale CGNAT (100.64.0.0/10)
        XCTAssertTrue(BridgeURL.isLikelyPrivateNetworkHost("10.0.0.1"))
        XCTAssertTrue(BridgeURL.isLikelyPrivateNetworkHost("172.16.0.1"))
        XCTAssertTrue(BridgeURL.isLikelyPrivateNetworkHost("172.31.255.254"))
        XCTAssertTrue(BridgeURL.isLikelyPrivateNetworkHost("192.168.1.42"))
        XCTAssertTrue(BridgeURL.isLikelyPrivateNetworkHost("169.254.12.34"))
        XCTAssertTrue(BridgeURL.isLikelyPrivateNetworkHost("100.64.0.1"))
        XCTAssertTrue(BridgeURL.isLikelyPrivateNetworkHost("100.127.255.254"))

        // IPv6 ULA (fc00::/7 including fd00::/8) and link-local (fe80::/10)
        XCTAssertTrue(BridgeURL.isLikelyPrivateNetworkHost("fc00::1"))
        XCTAssertTrue(BridgeURL.isLikelyPrivateNetworkHost("fd00::1"))
        XCTAssertTrue(BridgeURL.isLikelyPrivateNetworkHost("fd7a:115c:a1e0::1"))
        XCTAssertTrue(BridgeURL.isLikelyPrivateNetworkHost("[fd7a:115c:a1e0::1]"))
        XCTAssertTrue(BridgeURL.isLikelyPrivateNetworkHost("fe80::1%en0"))
        XCTAssertTrue(BridgeURL.isLikelyPrivateNetworkHost("::ffff:100.64.0.10"))

        // Public hosts and spoofed prefixes MUST be rejected
        XCTAssertFalse(BridgeURL.isLikelyPrivateNetworkHost("100.attacker.com"))
        XCTAssertFalse(BridgeURL.isLikelyPrivateNetworkHost("100.63.255.255"))
        XCTAssertFalse(BridgeURL.isLikelyPrivateNetworkHost("100.128.0.1"))
        XCTAssertFalse(BridgeURL.isLikelyPrivateNetworkHost("172.15.255.255"))
        XCTAssertFalse(BridgeURL.isLikelyPrivateNetworkHost("172.32.0.1"))
        XCTAssertFalse(BridgeURL.isLikelyPrivateNetworkHost("192.169.0.1"))
        XCTAssertFalse(BridgeURL.isLikelyPrivateNetworkHost("8.8.8.8"))
        XCTAssertFalse(BridgeURL.isLikelyPrivateNetworkHost("example.com"))
        XCTAssertFalse(BridgeURL.isLikelyPrivateNetworkHost("2001:4860:4860::8888"))
        XCTAssertFalse(BridgeURL.isLikelyPrivateNetworkHost("::ffff:8.8.8.8"))
        XCTAssertFalse(BridgeURL.isLikelyPrivateNetworkHost(".local"))
        XCTAssertFalse(BridgeURL.isLikelyPrivateNetworkHost(""))
    }

    func testCleartextDisallowedOnPublicHostsOnly() throws {
        let publicHTTP = try XCTUnwrap(BridgeURL.normalize("http://100.attacker.com:8787"))
        XCTAssertTrue(BridgeURL.isCleartextDisallowed(for: publicHTTP))

        let publicHTTPS = try XCTUnwrap(BridgeURL.normalize("https://100.attacker.com:8787"))
        XCTAssertFalse(BridgeURL.isCleartextDisallowed(for: publicHTTPS))

        let privateHTTP = try XCTUnwrap(BridgeURL.normalize("http://100.64.0.10:8787"))
        XCTAssertFalse(BridgeURL.isCleartextDisallowed(for: privateHTTP))

        let privateIPv6HTTP = try XCTUnwrap(BridgeURL.normalize("http://[fd7a:115c:a1e0::1]:8787"))
        XCTAssertFalse(BridgeURL.isCleartextDisallowed(for: privateIPv6HTTP))
    }
}
