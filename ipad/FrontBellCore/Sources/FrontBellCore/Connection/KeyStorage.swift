import Foundation
import Security

/// The few secrets the app keeps. Values are opaque bytes; the keychain stores
/// each one for this device only, available after the first unlock.
public enum SecretKey: String, Sendable, CaseIterable {
    case deviceLink = "device-link"
    case outboxKey = "outbox-key"
    case doorPIN = "door-pin"
    case doorPINAttempts = "door-pin-attempts"
    case bellAccount = "bell-account"
    case bellBook = "bell-book"
}

public enum KeyStorageError: Error, Equatable, Sendable {
    case keychain(OSStatus)
}

public protocol KeyStorage: Sendable {
    func save(_ data: Data, for key: SecretKey) throws
    func load(_ key: SecretKey) throws -> Data?
    func delete(_ key: SecretKey) throws
}

public final class InMemoryKeyStorage: KeyStorage, @unchecked Sendable {
    private let lock = NSLock()
    private var values: [SecretKey: Data] = [:]

    public init() {}

    public func save(_ data: Data, for key: SecretKey) throws {
        lock.lock(); values[key] = data; lock.unlock()
    }

    public func load(_ key: SecretKey) throws -> Data? {
        lock.lock(); defer { lock.unlock() }
        return values[key]
    }

    public func delete(_ key: SecretKey) throws {
        lock.lock(); values[key] = nil; lock.unlock()
    }
}

public struct KeychainKeyStorage: KeyStorage {
    private let service: String

    public init(service: String = "open-front-bell") {
        self.service = service
    }

    private func query(for key: SecretKey) -> [CFString: Any] {
        [
            kSecClass: kSecClassGenericPassword,
            kSecAttrService: service,
            kSecAttrAccount: key.rawValue
        ]
    }

    public func save(_ data: Data, for key: SecretKey) throws {
        let base = query(for: key)
        let attributes: [CFString: Any] = [kSecValueData: data]
        let updateStatus = SecItemUpdate(base as CFDictionary, attributes as CFDictionary)
        if updateStatus == errSecSuccess { return }
        guard updateStatus == errSecItemNotFound else { throw KeyStorageError.keychain(updateStatus) }

        var item = base
        item[kSecValueData] = data
        item[kSecAttrAccessible] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        let addStatus = SecItemAdd(item as CFDictionary, nil)
        guard addStatus == errSecSuccess else { throw KeyStorageError.keychain(addStatus) }
    }

    public func load(_ key: SecretKey) throws -> Data? {
        var query = query(for: key)
        query[kSecReturnData] = true
        query[kSecMatchLimit] = kSecMatchLimitOne
        var result: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        if status == errSecItemNotFound { return nil }
        guard status == errSecSuccess, let data = result as? Data else {
            throw KeyStorageError.keychain(status)
        }
        return data
    }

    public func delete(_ key: SecretKey) throws {
        let status = SecItemDelete(query(for: key) as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else {
            throw KeyStorageError.keychain(status)
        }
    }
}
