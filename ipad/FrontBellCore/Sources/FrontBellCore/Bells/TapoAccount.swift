import Foundation

/// The Tapo account, already reduced to the 32-byte form the KLAP login uses.
/// The email and password themselves are never stored, kept, logged or put in
/// an error. This is what rests in `KeyStorage` under `SecretKey.bellAccount`.
public struct TapoAccount: Sendable, Equatable {
    let authHash: Data

    public init(email: String, password: String) {
        authHash = TapoCrypto.authHash(email: email, password: password)
    }

    public init?(authHash: Data) {
        guard authHash.count == 32 else { return nil }
        self.authHash = authHash
    }

    /// The stored form, for tests and for storing in KeyStorage.
    public var storedHash: Data { authHash }

    public func save(to storage: any KeyStorage) throws {
        try storage.save(authHash, for: .bellAccount)
    }

    public static func load(from storage: any KeyStorage) throws -> TapoAccount? {
        guard let data = try storage.load(.bellAccount) else { return nil }
        return TapoAccount(authHash: data)
    }

    public static func remove(from storage: any KeyStorage) throws {
        try storage.delete(.bellAccount)
    }
}
