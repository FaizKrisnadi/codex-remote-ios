import Darwin
import Foundation

enum BridgeURL {
    static func normalize(_ raw: String) -> URL? {
        var candidate = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !candidate.isEmpty else {
            return nil
        }

        let hadExplicitScheme = candidate.contains("://")
        if !hadExplicitScheme {
            candidate = "http://\(candidate)"
        }

        guard var components = URLComponents(string: candidate),
              let rawScheme = components.scheme?.lowercased() else {
            return nil
        }

        switch rawScheme {
        case "ws":
            components.scheme = "http"
        case "wss":
            components.scheme = "https"
        case "http", "https":
            break
        default:
            return nil
        }

        guard let host = components.host, !host.isEmpty else {
            return nil
        }

        if components.user != nil || components.password != nil {
            return nil
        }

        if !hadExplicitScheme && !isLikelyPrivateNetworkHost(host) {
            components.scheme = "https"
        }

        components.query = nil
        components.fragment = nil
        components.path = ""

        return components.url
    }

    static func webSocketURL(from baseURL: URL) -> URL {
        var components = URLComponents(url: baseURL, resolvingAgainstBaseURL: false) ?? URLComponents()
        if components.path.hasSuffix("/") {
            components.path.removeLast()
        }
        components.path = components.path + "/rpc"

        if components.scheme?.lowercased() == "https" {
            components.scheme = "wss"
        } else {
            components.scheme = "ws"
        }

        return components.url ?? baseURL
    }

    static func isCleartextDisallowed(for url: URL) -> Bool {
        guard let scheme = url.scheme?.lowercased(),
              scheme == "http" || scheme == "ws" else {
            return false
        }

        guard let host = url.host, !host.isEmpty else {
            return true
        }

        return !isLikelyPrivateNetworkHost(host)
    }

    static func isLikelyPrivateNetworkHost(_ host: String) -> Bool {
        var normalized = host
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()

        guard !normalized.isEmpty else {
            return false
        }

        if normalized.hasPrefix("[") && normalized.hasSuffix("]") {
            normalized = String(normalized.dropFirst().dropLast())
        }

        if normalized.hasSuffix(".") {
            normalized.removeLast()
        }

        guard !normalized.isEmpty else {
            return false
        }

        if normalized == "localhost" {
            return true
        }

        if normalized.hasSuffix(".local"),
           normalized.count > ".local".count,
           !normalized.hasPrefix("."),
           !normalized.contains("..") {
            return true
        }

        var addr4 = in_addr()
        if inet_pton(AF_INET, normalized, &addr4) == 1 {
            let ip = UInt32(bigEndian: addr4.s_addr)
            let a = UInt8((ip >> 24) & 0xFF)
            let b = UInt8((ip >> 16) & 0xFF)
            return isPrivateIPv4(a: a, b: b)
        }

        if normalized.contains(":") {
            let ipv6Candidate = normalized.split(separator: "%", maxSplits: 1).first.map(String.init) ?? normalized
            var addr6 = in6_addr()
            if inet_pton(AF_INET6, ipv6Candidate, &addr6) == 1 {
                let bytes = withUnsafeBytes(of: &addr6) { Array($0) }
                guard bytes.count == 16 else { return false }

                // Loopback ::1
                if bytes[0..<15].allSatisfy({ $0 == 0 }) && bytes[15] == 1 {
                    return true
                }

                // Unique Local Address fc00::/7 (includes fd00::/8)
                if (bytes[0] & 0xFE) == 0xFC {
                    return true
                }

                // Link-local fe80::/10
                if bytes[0] == 0xFE && (bytes[1] & 0xC0) == 0x80 {
                    return true
                }

                // IPv4-mapped IPv6 ::ffff:a.b.c.d
                if bytes[0..<10].allSatisfy({ $0 == 0 }) && bytes[10] == 0xFF && bytes[11] == 0xFF {
                    return isPrivateIPv4(a: bytes[12], b: bytes[13])
                }

                return false
            }
        }

        return false
    }

    private static func isPrivateIPv4(a: UInt8, b: UInt8) -> Bool {
        a == 127 ||
        a == 10 ||
        (a == 172 && (16...31).contains(b)) ||
        (a == 192 && b == 168) ||
        (a == 169 && b == 254) ||
        (a == 100 && (64...127).contains(b))
    }
}
