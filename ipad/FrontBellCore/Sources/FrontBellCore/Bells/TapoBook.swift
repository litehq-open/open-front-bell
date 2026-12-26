import Foundation

/// A bell the finder has seen, with the address where it was last found.
public struct SavedBell: Codable, Equatable, Sendable {
    public let id: String
    public let address: String

    public init(id: String, address: String) {
        self.id = id
        self.address = address
    }

    public var tapoAddress: TapoAddress? { TapoAddress(address) }
}

/// The small book of bell ids and their last addresses, kept in KeyStorage.
/// No account data is in it.
actor TapoBellBook {
    private let storage: any KeyStorage

    init(storage: any KeyStorage) {
        self.storage = storage
    }

    func savedBells() throws -> [SavedBell] {
        let map = try load()
        return map.map { SavedBell(id: $0.key, address: $0.value.description) }
            .sorted { $0.id < $1.id }
    }

    func address(for id: String) throws -> TapoAddress? {
        try load()[id]
    }

    func remember(id: String, address: TapoAddress) throws {
        var map = try load()
        map[id] = address
        try save(map)
    }

    func forget(id: String) throws {
        var map = try load()
        guard map.removeValue(forKey: id) != nil else { return }
        try save(map)
    }

    private func load() throws -> [String: TapoAddress] {
        guard let data = try storage.load(.bellBook), !data.isEmpty else { return [:] }
        guard let list = try? JSONDecoder().decode([SavedBell].self, from: data) else {
            return [:]
        }
        var result: [String: TapoAddress] = [:]
        for entry in list {
            if !entry.id.isEmpty, let address = TapoAddress(entry.address) {
                result[entry.id] = address
            }
        }
        return result
    }

    private func save(_ map: [String: TapoAddress]) throws {
        if map.isEmpty {
            try storage.delete(.bellBook)
            return
        }
        let list = map.map { SavedBell(id: $0.key, address: $0.value.description) }
            .sorted { $0.id < $1.id }
        let data = try JSONEncoder().encode(list)
        try storage.save(data, for: .bellBook)
    }
}
