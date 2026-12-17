import Foundation

/// Guards the local HLS proxy against SSRF.
///
/// URLs handed to the proxy come from third-party embed pages, so they must
/// never resolve to loopback, link-local, or private network addresses.
enum NetworkSafety {
    enum SafetyError: LocalizedError {
        case blockedProtocol
        case blockedAddress(String)
        case unresolvable(String)

        var errorDescription: String? {
            switch self {
            case .blockedProtocol:
                return "Only http(s) URLs are allowed."
            case let .blockedAddress(host):
                return "Blocked non-public address: \(host)"
            case let .unresolvable(host):
                return "Could not resolve \(host)."
            }
        }
    }

    static func validate(_ url: URL) async throws -> URL {
        guard let scheme = url.scheme?.lowercased(),
              scheme == "http" || scheme == "https" else {
            throw SafetyError.blockedProtocol
        }
        guard let host = url.host, !host.isEmpty else {
            throw SafetyError.unresolvable(url.absoluteString)
        }

        if host.lowercased() == "localhost" || host.lowercased().hasSuffix(".localhost") {
            throw SafetyError.blockedAddress(host)
        }

        let addresses = try resolve(host)
        guard !addresses.isEmpty else { throw SafetyError.unresolvable(host) }
        for address in addresses where isPrivate(address) {
            throw SafetyError.blockedAddress("\(host) -> \(address)")
        }
        return url
    }

    // MARK: - Address classification

    static func isPrivate(_ address: String) -> Bool {
        let ip = address.lowercased()

        if ip.contains(":") {
            // IPv6 (may include an IPv4-mapped suffix)
            if let mapped = ip.split(separator: ":").last, mapped.contains(".") {
                return isPrivate(String(mapped))
            }
            return ip == "::" || ip == "::1"
                || ip.hasPrefix("fc") || ip.hasPrefix("fd")
                || ip.hasPrefix("fe8") || ip.hasPrefix("fe9")
                || ip.hasPrefix("fea") || ip.hasPrefix("feb")
        }

        let parts = ip.split(separator: ".").compactMap { Int($0) }
        guard parts.count == 4 else { return true }
        let a = parts[0]
        let b = parts[1]
        return a == 0
            || a == 10
            || a == 127
            || (a == 100 && (64 ... 127).contains(b))
            || (a == 169 && b == 254)
            || (a == 172 && (16 ... 31).contains(b))
            || (a == 192 && b == 168)
            || a >= 224
    }

    // MARK: - DNS

    static func resolve(_ host: String) throws -> [String] {
        var hints = addrinfo(
            ai_flags: 0,
            ai_family: AF_UNSPEC,
            ai_socktype: SOCK_STREAM,
            ai_protocol: 0,
            ai_addrlen: 0,
            ai_canonname: nil,
            ai_addr: nil,
            ai_next: nil
        )
        var result: UnsafeMutablePointer<addrinfo>?
        let status = getaddrinfo(host, nil, &hints, &result)
        guard status == 0, let first = result else {
            throw SafetyError.unresolvable(host)
        }
        defer { freeaddrinfo(result) }

        var addresses: [String] = []
        var pointer: UnsafeMutablePointer<addrinfo>? = first
        while let info = pointer {
            if let sockaddr = info.pointee.ai_addr {
                var buffer = [CChar](repeating: 0, count: Int(NI_MAXHOST))
                if getnameinfo(
                    sockaddr,
                    info.pointee.ai_addrlen,
                    &buffer,
                    socklen_t(buffer.count),
                    nil,
                    0,
                    NI_NUMERICHOST
                ) == 0 {
                    addresses.append(String(cString: buffer))
                }
            }
            pointer = info.pointee.ai_next
        }
        return addresses
    }
}
