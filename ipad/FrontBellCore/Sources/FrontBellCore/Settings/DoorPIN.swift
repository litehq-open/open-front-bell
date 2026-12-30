import CommonCrypto
import Foundation

public enum DoorPINError: Error, Equatable, Sendable {
    case invalidLength
    case tooEasy
    case notSet
    case alreadySet
    case hashingFailed
    case unreadable
}

public enum PINCheck: Equatable, Sendable {
    case correct
    case wrong(remainingTries: Int)
    case lockedOut(remainingSeconds: Int)
}

public enum PINChange: Equatable, Sendable {
    case changed
    case wrongCurrentPIN(remainingTries: Int)
    case lockedOut(remainingSeconds: Int)
}

/// The settings PIN. It is kept only as a salted PBKDF2-HMAC-SHA256 hash, and
/// repeated groups of five wrong tries start waits that survive a restart.
public actor DoorPIN {
    public static let minimumLength = 4
    public static let maximumLength = 12
    public static let minimumIterations = 600_000
    public static let maxWrongTries = 5
    public static let waitDuration: TimeInterval = 60

    private struct StoredPIN: Codable {
        var version: Int
        var salt: Data
        var iterations: Int
        var hash: Data
    }

    private struct StoredAttempts: Codable {
        var wrongCount: Int
        var lockedUntil: Date?
        var lockDuration: TimeInterval? = nil
    }

    private static let recordVersion = 1
    private static let saltLength = 16
    private static let hashLength = 32

    private let keyStorage: any KeyStorage
    private let time: any TimeSource
    private let iterations: Int

    public init(
        keyStorage: any KeyStorage,
        time: any TimeSource = SystemTime(),
        iterations: Int = DoorPIN.minimumIterations
    ) {
        self.keyStorage = keyStorage
        self.time = time
        self.iterations = max(DoorPIN.minimumIterations, iterations)
    }

    public func isSet() throws -> Bool {
        try loadRecord() != nil
    }

    /// Seconds left in the current wait, or 0 when the PIN may be tried.
    public func remainingWaitSeconds() throws -> Int {
        let now = time.now()
        let attempts = try currentAttempts(at: now)
        return Self.remainingSeconds(attempts, at: now)
    }

    public func verify(_ pin: String) throws -> PINCheck {
        guard Self.hasValidLength(pin) else { throw DoorPINError.invalidLength }
        guard let record = try loadRecord() else { throw DoorPINError.notSet }

        let now = time.now()
        var attempts = try currentAttempts(at: now)
        let remaining = Self.remainingSeconds(attempts, at: now)
        if remaining > 0 {
            return .lockedOut(remainingSeconds: remaining)
        }

        guard let candidate = Self.derive(pin: pin, salt: record.salt, iterations: record.iterations) else {
            throw DoorPINError.hashingFailed
        }
        if Self.constantTimeEqual(candidate, record.hash) {
            try clearAttempts()
            return .correct
        }

        attempts.wrongCount += 1
        if attempts.wrongCount.isMultiple(of: Self.maxWrongTries) {
            let duration = Self.waitDuration(forWrongCount: attempts.wrongCount)
            attempts.lockDuration = duration
            attempts.lockedUntil = now.addingTimeInterval(duration)
            try saveAttempts(attempts)
            return .lockedOut(remainingSeconds: Self.remainingSeconds(attempts, at: now))
        }
        attempts.lockedUntil = nil
        attempts.lockDuration = nil
        try saveAttempts(attempts)
        return .wrong(remainingTries: Self.maxWrongTries - attempts.wrongCount % Self.maxWrongTries)
    }

    /// Sets the first PIN. Changing an existing PIN needs `change(from:to:)`.
    public func set(_ pin: String) throws {
        try Self.validate(pin)
        if try loadRecord() != nil { throw DoorPINError.alreadySet }
        try store(pin)
    }

    /// Changes the PIN only when the old one is right. A wrong old PIN counts as a wrong try.
    public func change(from oldPIN: String, to newPIN: String) throws -> PINChange {
        guard try loadRecord() != nil else { throw DoorPINError.notSet }
        try Self.validate(newPIN)
        switch try verify(oldPIN) {
        case .correct:
            try store(newPIN)
            return .changed
        case .wrong(let remainingTries):
            return .wrongCurrentPIN(remainingTries: remainingTries)
        case .lockedOut(let remainingSeconds):
            return .lockedOut(remainingSeconds: remainingSeconds)
        }
    }

    static func validate(_ pin: String) throws {
        guard hasValidLength(pin) else { throw DoorPINError.invalidLength }
        let digits = pin.map { Int(String($0)) ?? -1 }
        if Set(digits).count == 1 { throw DoorPINError.tooEasy }
        let upward = digits.enumerated().allSatisfy { offset, digit in
            digit == (digits[0] + offset) % 10
        }
        let downward = digits.enumerated().allSatisfy { offset, digit in
            digit == ((digits[0] - offset) % 10 + 10) % 10
        }
        if upward || downward { throw DoorPINError.tooEasy }
    }

    static func hasValidLength(_ pin: String) -> Bool {
        (Self.minimumLength...Self.maximumLength).contains(pin.count) && pin.allSatisfy { $0.isASCII && $0.isNumber }
    }

    private static func waitDuration(forWrongCount count: Int) -> TimeInterval {
        switch count / maxWrongTries {
        case 1: return 60
        case 2: return 5 * 60
        case 3: return 15 * 60
        default: return 60 * 60
        }
    }

    static func constantTimeEqual(_ lhs: Data, _ rhs: Data) -> Bool {
        guard lhs.count == rhs.count else { return false }
        let left = [UInt8](lhs)
        let right = [UInt8](rhs)
        var difference: UInt8 = 0
        for index in left.indices {
            difference |= left[index] ^ right[index]
        }
        return difference == 0
    }

    private func store(_ pin: String) throws {
        let salt = Self.randomSalt()
        guard let hash = Self.derive(pin: pin, salt: salt, iterations: iterations) else {
            throw DoorPINError.hashingFailed
        }
        let record = StoredPIN(version: Self.recordVersion, salt: salt, iterations: iterations, hash: hash)
        let data = try JSONEncoder().encode(record)
        try keyStorage.save(data, for: .doorPIN)
        try clearAttempts()
    }

    private func loadRecord() throws -> StoredPIN? {
        guard let data = try keyStorage.load(.doorPIN) else { return nil }
        guard let record = try? JSONDecoder().decode(StoredPIN.self, from: data),
              record.version == Self.recordVersion,
              record.salt.count == Self.saltLength,
              record.hash.count == Self.hashLength,
              record.iterations >= Self.minimumIterations else {
            throw DoorPINError.unreadable
        }
        return record
    }

    private func loadAttempts() -> StoredAttempts {
        guard let data = try? keyStorage.load(.doorPINAttempts),
              let stored = try? JSONDecoder().decode(StoredAttempts.self, from: data) else {
            return StoredAttempts(wrongCount: 0, lockedUntil: nil)
        }
        return stored
    }

    private func saveAttempts(_ attempts: StoredAttempts) throws {
        if attempts.wrongCount <= 0 && attempts.lockedUntil == nil {
            try clearAttempts()
            return
        }
        let data = try JSONEncoder().encode(attempts)
        try keyStorage.save(data, for: .doorPINAttempts)
    }

    private func clearAttempts() throws {
        try keyStorage.delete(.doorPINAttempts)
    }

    /// Keeps a lockout between zero and one minute even if the iPad's clock was moved back.
    private func currentAttempts(at now: Date) throws -> StoredAttempts {
        var attempts = loadAttempts()
        guard let lockedUntil = attempts.lockedUntil else { return attempts }
        let left = lockedUntil.timeIntervalSince(now)
        if left <= 0 {
            attempts.lockedUntil = nil
            try saveAttempts(attempts)
        } else if left > (attempts.lockDuration ?? Self.waitDuration) {
            let duration = attempts.lockDuration ?? Self.waitDuration
            attempts.lockDuration = duration
            attempts.lockedUntil = now.addingTimeInterval(duration)
            try saveAttempts(attempts)
        }
        return attempts
    }

    private static func remainingSeconds(_ attempts: StoredAttempts, at now: Date) -> Int {
        guard let lockedUntil = attempts.lockedUntil else { return 0 }
        let left = lockedUntil.timeIntervalSince(now)
        guard left > 0 else { return 0 }
        return max(1, Int(min(left, attempts.lockDuration ?? waitDuration).rounded(.up)))
    }

    private static func randomSalt() -> Data {
        var rng = SystemRandomNumberGenerator()
        var bytes = [UInt8](repeating: 0, count: saltLength)
        for index in bytes.indices {
            bytes[index] = UInt8.random(in: 0...255, using: &rng)
        }
        return Data(bytes)
    }

    private static func derive(pin: String, salt: Data, iterations: Int) -> Data? {
        let pinBytes = Array(pin.utf8)
        var derived = [UInt8](repeating: 0, count: hashLength)
        let status = pinBytes.withUnsafeBytes { pinRaw -> Int32 in
            salt.withUnsafeBytes { saltRaw -> Int32 in
                derived.withUnsafeMutableBytes { outRaw -> Int32 in
                    CCKeyDerivationPBKDF(
                        UInt32(kCCPBKDF2),
                        pinRaw.bindMemory(to: Int8.self).baseAddress,
                        pinRaw.count,
                        saltRaw.bindMemory(to: UInt8.self).baseAddress,
                        saltRaw.count,
                        UInt32(kCCPRFHmacAlgSHA256),
                        UInt32(iterations),
                        outRaw.bindMemory(to: UInt8.self).baseAddress,
                        outRaw.count
                    )
                }
            }
        }
        return status == Int32(kCCSuccess) ? Data(derived) : nil
    }
}
