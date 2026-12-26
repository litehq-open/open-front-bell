import Foundation
#if canImport(Darwin)
import Darwin
#endif

/// A bare IPv4 address, kept as one number so ranges are simple to compare.
struct IPv4: Hashable, Sendable, CustomStringConvertible {
    let value: UInt32

    init(value: UInt32) {
        self.value = value
    }

    init?(_ text: String) {
        let parts = text.split(separator: ".", omittingEmptySubsequences: false)
        guard parts.count == 4 else { return nil }
        var result: UInt32 = 0
        for part in parts {
            guard !part.isEmpty, part.allSatisfy(\.isNumber), let octet = UInt32(part), octet <= 255 else {
                return nil
            }
            result = (result << 8) | octet
        }
        self.value = result
    }

    var description: String {
        "\((value >> 24) & 255).\((value >> 16) & 255).\((value >> 8) & 255).\(value & 255)"
    }

    /// True only for the ranges a building's own network uses, plus loopback
    /// for tests on the same machine. The finder never scans or talks to a
    /// public address.
    var isLocalNetwork: Bool {
        let first = value & 0xFF00_0000
        if first == 0x0A00_0000 { return true } // 10.0.0.0/8
        if value & 0xFFF0_0000 == 0xAC10_0000 { return true } // 172.16.0.0/12
        if value & 0xFFFF_0000 == 0xC0A8_0000 { return true } // 192.168.0.0/16
        if value & 0xFFFF_0000 == 0xA9FE_0000 { return true } // 169.254.0.0/16, link-local
        if first == 0x7F00_0000 { return true } // 127.0.0.0/8, loopback (tests)
        return false
    }
}

/// Where a bell was last found: a local IPv4 address and its HTTP port.
/// Writing `"192.168.1.20"` means port 80; `"192.168.1.20:8080"` names a port
/// explicitly (tests use this).
public struct TapoAddress: Hashable, Sendable, Codable, CustomStringConvertible {
    public let host: String
    public let port: UInt16

    public init?(host: String, port: UInt16 = 80) {
        guard port != 0, let ip = IPv4(host), ip.isLocalNetwork else { return nil }
        self.host = ip.description
        self.port = port
    }

    public init?(_ text: String) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let parts = trimmed.split(separator: ":", omittingEmptySubsequences: false)
        switch parts.count {
        case 1:
            self.init(host: String(parts[0]), port: 80)
        case 2:
            guard let port = UInt16(parts[1]) else { return nil }
            self.init(host: String(parts[0]), port: port)
        default:
            return nil
        }
    }

    public var description: String {
        port == 80 ? host : "\(host):\(port)"
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        let text = try container.decode(String.self)
        guard let address = TapoAddress(text) else {
            throw DecodingError.dataCorruptedError(
                in: container, debugDescription: "Not a local IPv4 address")
        }
        self = address
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(description)
    }

    func url(path: String, query: String? = nil) -> URL? {
        var components = URLComponents()
        components.scheme = "http"
        components.host = host
        if port != 80 { components.port = Int(port) }
        components.path = path
        components.query = query
        return components.url
    }

    /// The one gate every local request passes through: plain HTTP to an IPv4
    /// address in a local range, on a port, with no user or hostname.
    static func allows(_ url: URL) -> Bool {
        guard url.scheme?.lowercased() == "http",
              let host = url.host, !host.isEmpty,
              url.user == nil, url.password == nil else { return false }
        let port = UInt16(exactly: url.port ?? 80) ?? 0
        guard port != 0, let ip = IPv4(host), ip.isLocalNetwork else { return false }
        return true
    }
}

/// One network interface as far as the finder cares: the iPad's own address
/// and the prefix length of the subnet.
public struct LocalSubnet: Equatable, Sendable {
    public let name: String
    public let address: String
    public let prefixLength: Int

    public init(name: String = "", address: String, prefixLength: Int) {
        self.name = name
        self.address = address
        self.prefixLength = prefixLength
    }
}

public protocol LocalNetworkProviding: Sendable {
    func subnets() -> [LocalSubnet]
}

/// Reads the active IPv4 interfaces. Wi-Fi gives one private subnet; other
/// interfaces (loopback, cellular, VPN tunnels without broadcast) are skipped.
public struct SystemLocalNetwork: LocalNetworkProviding {
    public init() {}

    public func subnets() -> [LocalSubnet] {
        #if canImport(Darwin)
        var interfaces: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&interfaces) == 0, let first = interfaces else { return [] }
        defer { freeifaddrs(first) }

        var result: [LocalSubnet] = []
        var cursor: UnsafeMutablePointer<ifaddrs>? = first
        while let current = cursor {
            let entry = current.pointee
            cursor = entry.ifa_next

            let flags = Int32(entry.ifa_flags)
            guard flags & IFF_UP != 0,
                  flags & IFF_RUNNING != 0,
                  flags & IFF_LOOPBACK == 0,
                  flags & IFF_BROADCAST != 0 else { continue }
            guard let addressPointer = entry.ifa_addr,
                  addressPointer.pointee.sa_family == UInt8(AF_INET),
                  let maskPointer = entry.ifa_netmask else { continue }

            let address = UnsafeRawPointer(addressPointer)
                .assumingMemoryBound(to: sockaddr_in.self).pointee
            let mask = UnsafeRawPointer(maskPointer)
                .assumingMemoryBound(to: sockaddr_in.self).pointee
            let ip = IPv4(value: UInt32(bigEndian: address.sin_addr.s_addr))
            let maskValue = UInt32(bigEndian: mask.sin_addr.s_addr)
            guard ip.isLocalNetwork else { continue }

            var prefix = 0
            var bit: UInt32 = 0x8000_0000
            while bit != 0, maskValue & bit != 0 {
                prefix += 1
                bit >>= 1
            }
            let expected: UInt32 = prefix == 0 ? 0 : ~UInt32(0) << UInt32(32 - prefix)
            guard maskValue == expected, prefix >= 8, prefix <= 30 else { continue }

            let name = String(cString: entry.ifa_name)
            result.append(LocalSubnet(name: name, address: ip.description, prefixLength: prefix))
        }
        return result
        #else
        return []
        #endif
    }
}

/// Turns local subnets into the addresses worth asking.
///
/// A subnet larger than a /22 is cut down to the /22 around the iPad's own
/// address, so a /16 Wi-Fi never turns into 65,534 requests. Across all
/// interfaces the list is capped at 1,022 addresses (a /22 without its network
/// and broadcast addresses). The iPad's own address is skipped.
public enum BellScanner {
    public static let smallestPrefixLength = 22
    public static let maximumHosts = 1022

    public static func addresses(for subnets: [LocalSubnet], port: UInt16 = 80) -> [TapoAddress] {
        guard port != 0 else { return [] }
        var seen = Set<TapoAddress>()
        var result: [TapoAddress] = []
        result.reserveCapacity(maximumHosts)

        for subnet in subnets {
            guard result.count < maximumHosts else { break }
            guard let own = IPv4(subnet.address), own.isLocalNetwork else { continue }
            let prefix = max(smallestPrefixLength, min(32, subnet.prefixLength))
            // A /31 or /32 has no ordinary host range worth probing.
            guard prefix < 31 else { continue }
            let mask: UInt32 = ~UInt32(0) << UInt32(32 - prefix)
            let network = own.value & mask
            let broadcast = network | ~mask
            var candidate = network &+ 1
            while candidate < broadcast, result.count < maximumHosts {
                if candidate != own.value,
                   let address = TapoAddress(host: IPv4(value: candidate).description, port: port),
                   seen.insert(address).inserted {
                    result.append(address)
                }
                candidate &+= 1
            }
        }
        return result
    }
}
