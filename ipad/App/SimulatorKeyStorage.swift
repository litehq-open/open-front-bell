#if targetEnvironment(simulator)
import Foundation
import FrontBellCore

/// The unsigned simulator build used by the interface tests cannot reach the
/// keychain, so the simulator keeps each key's bytes in a file in the app's
/// own sandbox. A real iPad always uses `KeychainKeyStorage`.
enum SimulatorKeyStorageError: Error {
    case unreadable
}

final class SimulatorKeyStorage: KeyStorage, @unchecked Sendable {
    private let lock = NSLock()
    private let fileURL: URL

    init() {
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        let directory = support.appendingPathComponent("OpenFrontBell", isDirectory: true)
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        fileURL = directory.appendingPathComponent("simulator-keys.json")
    }

    func save(_ data: Data, for key: SecretKey) throws {
        lock.lock(); defer { lock.unlock() }
        var values = try read()
        values[key.rawValue] = data
        try write(values)
    }

    func load(_ key: SecretKey) throws -> Data? {
        lock.lock(); defer { lock.unlock() }
        return try read()[key.rawValue]
    }

    func delete(_ key: SecretKey) throws {
        lock.lock(); defer { lock.unlock() }
        var values = try read()
        guard values.removeValue(forKey: key.rawValue) != nil else { return }
        try write(values)
    }

    private func read() throws -> [String: Data] {
        guard FileManager.default.fileExists(atPath: fileURL.path) else { return [:] }
        do {
            let data = try Data(contentsOf: fileURL)
            return try JSONDecoder().decode([String: Data].self, from: data)
        } catch {
            throw SimulatorKeyStorageError.unreadable
        }
    }

    private func write(_ values: [String: Data]) throws {
        let data = try JSONEncoder().encode(values)
        try data.write(to: fileURL, options: .atomic)
    }
}
#endif
