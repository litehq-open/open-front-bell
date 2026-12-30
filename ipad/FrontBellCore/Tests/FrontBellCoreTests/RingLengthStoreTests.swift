import Foundation
import Testing
@testable import FrontBellCore

@Test func ringLengthStoreMigratesLegacyValueAndDefaultsWhenMissing() async throws {
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent("ring-store-\(UUID().uuidString)")
    defer { try? FileManager.default.removeItem(at: directory) }
    let store = RingLengthStore(directory: directory)
    #expect(await store.seconds(migrating: 10) == 10)
    #expect(await RingLengthStore(directory: directory).seconds(migrating: 3) == 10)

    let otherDirectory = FileManager.default.temporaryDirectory.appendingPathComponent("ring-store-\(UUID().uuidString)")
    defer { try? FileManager.default.removeItem(at: otherDirectory) }
    #expect(await RingLengthStore(directory: otherDirectory).seconds() == 5)
}

@Test func ringLengthStoreRefusesValuesOutsidePicker() async throws {
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent("ring-store-\(UUID().uuidString)")
    defer { try? FileManager.default.removeItem(at: directory) }
    let store = RingLengthStore(directory: directory)
    for value in [0, 4, 6, 11] {
        await #expect(throws: RingLengthError.invalid) { try await store.save(value) }
    }
    #expect(await store.seconds() == 5)
}
