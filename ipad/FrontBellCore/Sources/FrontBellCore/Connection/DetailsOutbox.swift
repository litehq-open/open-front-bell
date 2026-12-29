import Foundation
import CryptoKit

public enum OutboxError: Error, Equatable, Sendable {
    case full
    case encryption
    case unreadable
}

public enum OutboxResult: Equatable, Sendable {
    case empty
    case sent
    case companyGone
    case invalid
    case stopped
    case busy
}

/// Keeps visitor details until the connected system has them, then deletes them.
/// Everything waits in one encrypted file and is sent oldest first with the same id
/// on every try, so a lost reply can be repeated safely.
public actor DetailsOutbox {
    static let maxWaiting = 200
    static let maxAge: TimeInterval = 7 * 24 * 60 * 60
    static let firstWait: TimeInterval = 5
    static let maxWait: TimeInterval = 15 * 60

    private struct Entry: Codable {
        var id: UUID
        var details: VisitorDetails
        var queuedAt: Date
    }

    private struct Stored: Codable {
        var entries: [Entry]
        var expiredCount: Int
    }

    private let keyStorage: any KeyStorage
    private let time: any TimeSource
    nonisolated let fileURL: URL

    private var loaded = false
    private var entries: [Entry] = []
    private var expired = 0
    private var generation = 0
    private var flushCounter = 0
    private var activeFlush: Int?

    public init(keyStorage: any KeyStorage, directory: URL? = nil, time: any TimeSource = SystemTime()) {
        self.keyStorage = keyStorage
        self.time = time
        self.fileURL = AppSupport.file(named: AppSupport.outboxFileName, directory: directory)
    }

    public var waitingCount: Int {
        do { try loadIfNeeded() } catch { return 0 }
        purgeOld()
        return entries.count
    }

    /// How many details were deleted unsent because they were older than 7 days.
    public var expiredCount: Int {
        do { try loadIfNeeded() } catch { return 0 }
        purgeOld()
        return expired
    }

    /// Adds details to the back of the queue and returns the id used on every try.
    /// Adding an id that is already waiting returns that id without adding a copy.
    /// Refuses with `OutboxError.full` when 200 details are already waiting.
    @discardableResult
    public func add(_ details: VisitorDetails, id: UUID = UUID()) throws -> UUID {
        try loadIfNeeded()
        let purged = purgeOld()
        if entries.contains(where: { $0.id == id }) {
            if purged { try? writeToDisk() }
            return id
        }
        if entries.count >= Self.maxWaiting {
            if purged { try? writeToDisk() }
            throw OutboxError.full
        }
        let entry = Entry(id: id, details: details, queuedAt: time.now())
        entries.append(entry)
        do {
            try writeToDisk()
        } catch {
            entries.removeAll { $0.id == id }
            if purged { try? writeToDisk() }
            throw error
        }
        return entry.id
    }

    /// Sends waiting details oldest first. Stops when the queue is empty, when the
    /// system says a company is gone or a message is invalid, or when the wait is cancelled.
    /// Only one flush runs at a time; a second call returns `.busy` without sending.
    public func flush(using client: SystemClient) async throws -> OutboxResult {
        try loadIfNeeded()
        guard activeFlush == nil else { return .busy }
        flushCounter += 1
        let thisFlush = flushCounter
        activeFlush = thisFlush
        defer {
            if activeFlush == thisFlush { activeFlush = nil }
        }
        let flushGeneration = generation
        if purgeOld() { try? writeToDisk() }
        var sentAny = false
        var wait = Self.firstWait

        while let entry = entries.first {
            if generation != flushGeneration { return .stopped }
            do {
                try await client.send(details: entry.details, id: entry.id)
                if generation != flushGeneration { return .stopped }
                removeEntry(id: entry.id)
                try writeToDisk()
                sentAny = true
                wait = Self.firstWait
            } catch SystemError.gone {
                if generation != flushGeneration { return .stopped }
                removeEntry(id: entry.id)
                try writeToDisk()
                return .companyGone
            } catch SystemError.invalid {
                if generation != flushGeneration { return .stopped }
                removeEntry(id: entry.id)
                try writeToDisk()
                return .invalid
            } catch SystemError.unavailable {
                if generation != flushGeneration { return .stopped }
                let delay = wait
                wait = min(wait * 2, Self.maxWait)
                do {
                    try await time.sleep(for: .milliseconds(Int64((delay * 1000).rounded())))
                } catch {
                    return .stopped
                }
                if generation != flushGeneration { return .stopped }
            } catch SystemError.tooMany(let retryAfter) {
                if generation != flushGeneration { return .stopped }
                let delay = max(wait, retryAfter ?? 0)
                wait = min(wait * 2, Self.maxWait)
                do {
                    try await time.sleep(for: .milliseconds(Int64((delay * 1000).rounded())))
                } catch {
                    return .stopped
                }
                if generation != flushGeneration { return .stopped }
            }
        }
        return sentAny ? .sent : .empty
    }

    /// Sends queued details without sleeping for a retry. Used by the periodic
    /// health tick so an offline system cannot delay the next health message.
    public func flushOnce(using client: SystemClient) async throws -> OutboxResult {
        try loadIfNeeded()
        guard activeFlush == nil else { return .busy }
        flushCounter += 1
        let thisFlush = flushCounter
        activeFlush = thisFlush
        defer { if activeFlush == thisFlush { activeFlush = nil } }
        let flushGeneration = generation
        if purgeOld() { try? writeToDisk() }
        var sentAny = false
        while let entry = entries.first {
            if generation != flushGeneration { return .stopped }
            do {
                try await client.send(details: entry.details, id: entry.id)
                if generation != flushGeneration { return .stopped }
                removeEntry(id: entry.id)
                try writeToDisk()
                sentAny = true
            } catch SystemError.gone {
                if generation != flushGeneration { return .stopped }
                removeEntry(id: entry.id)
                try writeToDisk()
                return .companyGone
            } catch SystemError.invalid {
                if generation != flushGeneration { return .stopped }
                removeEntry(id: entry.id)
                try writeToDisk()
                return .invalid
            } catch SystemError.unavailable, SystemError.tooMany {
                return sentAny ? .sent : .stopped
            }
        }
        return sentAny ? .sent : .empty
    }

    /// Forgets every waiting detail and the key that opens the file.
    public func clear() {
        generation += 1
        activeFlush = nil
        loaded = true
        entries = []
        expired = 0
        try? FileManager.default.removeItem(at: fileURL)
        try? keyStorage.delete(.outboxKey)
    }

    private func removeEntry(id: UUID) {
        entries.removeAll { $0.id == id }
    }

    private func loadIfNeeded() throws {
        guard !loaded else { return }
        let stored = try readFromDisk()
        entries = stored.entries
        expired = stored.expiredCount
        loaded = true
        if purgeOld() { try? writeToDisk() }
    }

    @discardableResult
    private func purgeOld() -> Bool {
        let cutoff = time.now().addingTimeInterval(-Self.maxAge)
        let kept = entries.filter { $0.queuedAt >= cutoff }
        let removed = entries.count - kept.count
        guard removed > 0 else { return false }
        entries = kept
        expired += removed
        return true
    }

    private func loadKey() throws -> SymmetricKey? {
        guard let data = try keyStorage.load(.outboxKey), data.count == 32 else { return nil }
        return SymmetricKey(data: data)
    }

    private func keyForSaving() throws -> SymmetricKey {
        if let key = try loadKey() { return key }
        let key = SymmetricKey(size: .bits256)
        try keyStorage.save(key.withUnsafeBytes { Data($0) }, for: .outboxKey)
        return key
    }

    private func readFromDisk() throws -> Stored {
        guard FileManager.default.fileExists(atPath: fileURL.path) else {
            return Stored(entries: [], expiredCount: 0)
        }
        let data: Data
        do {
            data = try Data(contentsOf: fileURL)
        } catch {
            // The file may be temporarily unreadable (for example while the device is locked).
            throw OutboxError.unreadable
        }
        let keyData: Data?
        do {
            keyData = try keyStorage.load(.outboxKey)
        } catch {
            // The keychain may be temporarily unavailable; keep the file and try again later.
            throw OutboxError.unreadable
        }
        guard let keyData else {
            // The keychain clearly says there is no key, so the file can never be opened.
            try? FileManager.default.removeItem(at: fileURL)
            return Stored(entries: [], expiredCount: 0)
        }
        guard keyData.count == 32 else {
            try? FileManager.default.removeItem(at: fileURL)
            return Stored(entries: [], expiredCount: 0)
        }
        do {
            let key = SymmetricKey(data: keyData)
            let box = try AES.GCM.SealedBox(combined: data)
            let plain = try AES.GCM.open(box, using: key)
            return try JSONDecoder().decode(Stored.self, from: plain)
        } catch {
            // Both the file and the key were read; the data cannot be opened or decoded.
            try? FileManager.default.removeItem(at: fileURL)
            return Stored(entries: [], expiredCount: 0)
        }
    }

    private func writeToDisk() throws {
        let plain = try JSONEncoder().encode(Stored(entries: entries, expiredCount: expired))
        let key = try keyForSaving()
        let sealed = try AES.GCM.seal(plain, using: key)
        guard let combined = sealed.combined else { throw OutboxError.encryption }
        try FileManager.default.createDirectory(
            at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true
        )
        #if os(iOS)
        try combined.write(to: fileURL, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        #else
        try combined.write(to: fileURL, options: .atomic)
        #endif
        var url = fileURL
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try? url.setResourceValues(values)
    }
}
