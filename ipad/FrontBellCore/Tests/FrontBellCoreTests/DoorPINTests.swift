import Foundation
import Testing
@testable import FrontBellCore

private let goodPIN = "482913"

private func storedJSON(_ data: Data) throws -> [String: Any] {
    try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
}

@Test func pinAcceptsFourToTwelveDigitsAndRefusesWeakPins() async throws {
    let pin = DoorPIN(keyStorage: InMemoryKeyStorage(), time: FakeTime())
    for bad in ["", "123", "1234567890123", "12345a", "12 45", "١٢٣٤"] {
        await #expect(throws: DoorPINError.invalidLength) {
            try await pin.set(bad)
        }
    }
    for weak in [
        "0000", "111111", "999999999999",
        "123456", "234567", "345678", "456789", "567890", "678901", "789012", "890123", "901234", "012345",
        "654321", "543210", "432109", "321098", "210987", "109876", "098765", "987654",
        "1234", "4321", "123456789012", "210987654321", "8901", "1098",
    ] {
        await #expect(throws: DoorPINError.tooEasy) {
            try await pin.set(weak)
        }
    }
    #expect(try await pin.isSet() == false)
    try await pin.set("4829")
    #expect(try await pin.verify("4829") == .correct)
    #expect(try await pin.change(from: "4829", to: "482913482913") == .changed)
    #expect(try await pin.verify("482913482913") == .correct)
    #expect(try await pin.change(from: "482913482913", to: goodPIN) == .changed)
    #expect(try await pin.isSet())
}

@Test func anExistingSixDigitPINStillVerifiesAndCanBeChanged() async throws {
    let storage = InMemoryKeyStorage()
    let originalInstall = DoorPIN(keyStorage: storage, time: FakeTime())
    try await originalInstall.set("482913")

    let afterUpgrade = DoorPIN(keyStorage: storage, time: FakeTime())
    #expect(try await afterUpgrade.verify("482913") == .correct)
    #expect(try await afterUpgrade.change(from: "482913", to: "4829") == .changed)
    #expect(try await afterUpgrade.verify("4829") == .correct)
}

@Test func aStoredWaitWithoutDurationUsesItsLegacyOneMinuteClamp() async throws {
    struct LegacyAttempts: Encodable {
        let wrongCount: Int
        let lockedUntil: Date?
    }
    let storage = InMemoryKeyStorage()
    let time = FakeTime()
    let pin = DoorPIN(keyStorage: storage, time: time)
    try await pin.set(goodPIN)
    let legacy = try JSONEncoder().encode(LegacyAttempts(wrongCount: 5, lockedUntil: time.now().addingTimeInterval(60)))
    try storage.save(legacy, for: .doorPINAttempts)

    let upgraded = DoorPIN(keyStorage: storage, time: time)
    #expect(try await upgraded.remainingWaitSeconds() == 60)
    time.advance(by: -3600)
    #expect(try await upgraded.remainingWaitSeconds() == 60)
}

@Test func pinIsStoredOnlyAsASaltedSlowHash() async throws {
    let storage = InMemoryKeyStorage()
    let pin = DoorPIN(keyStorage: storage, time: FakeTime(), iterations: 1_000)
    try await pin.set(goodPIN)

    let data = try #require(try storage.load(.doorPIN))
    #expect(data.range(of: Data(goodPIN.utf8)) == nil)
    #expect(!String(decoding: data, as: UTF8.self).contains(goodPIN))

    let json = try storedJSON(data)
    let salt = try #require(json["salt"] as? String)
    let hash = try #require(json["hash"] as? String)
    let iterations = try #require(json["iterations"] as? Int)
    #expect(Data(base64Encoded: salt)?.count == 16)
    #expect(Data(base64Encoded: hash)?.count == 32)
    #expect(iterations >= 600_000)

    let secondStorage = InMemoryKeyStorage()
    let secondPin = DoorPIN(keyStorage: secondStorage, time: FakeTime())
    try await secondPin.set(goodPIN)
    let secondData = try #require(try secondStorage.load(.doorPIN))
    let secondJSON = try storedJSON(secondData)
    #expect(secondJSON["salt"] as? String != salt)
    #expect(secondJSON["hash"] as? String != hash)

    #expect(try await pin.verify(goodPIN) == .correct)
    #expect(try await pin.verify("192837") == .wrong(remainingTries: 4))
}

@Test func changingThePinNeedsTheOldOne() async throws {
    let storage = InMemoryKeyStorage()
    let time = FakeTime()
    let pin = DoorPIN(keyStorage: storage, time: time)
    await #expect(throws: DoorPINError.notSet) {
        _ = try await pin.change(from: goodPIN, to: "918273")
    }
    try await pin.set(goodPIN)
    await #expect(throws: DoorPINError.alreadySet) {
        try await pin.set("918273")
    }

    #expect(try await pin.change(from: "111111", to: "918273") == .wrongCurrentPIN(remainingTries: 4))
    #expect(try await pin.verify(goodPIN) == .correct)

    await #expect(throws: DoorPINError.tooEasy) {
        _ = try await pin.change(from: goodPIN, to: "000000")
    }
    #expect(try await pin.verify(goodPIN) == .correct)

    #expect(try await pin.change(from: goodPIN, to: "918273") == .changed)
    #expect(try await pin.verify(goodPIN) == .wrong(remainingTries: 4))
    #expect(try await pin.verify("918273") == .correct)
}

@Test func fiveWrongTriesMeanAOneMinuteWaitAndARightPinClearsTheCount() async throws {
    let time = FakeTime()
    let pin = DoorPIN(keyStorage: InMemoryKeyStorage(), time: time)
    try await pin.set(goodPIN)

    #expect(try await pin.verify("000001") == .wrong(remainingTries: 4))
    #expect(try await pin.verify("000002") == .wrong(remainingTries: 3))
    #expect(try await pin.verify("000003") == .wrong(remainingTries: 2))
    #expect(try await pin.verify("000004") == .wrong(remainingTries: 1))
    #expect(try await pin.verify("000005") == .lockedOut(remainingSeconds: 60))
    #expect(try await pin.verify(goodPIN) == .lockedOut(remainingSeconds: 60))
    #expect(try await pin.remainingWaitSeconds() == 60)

    time.advance(by: 30)
    #expect(try await pin.verify(goodPIN) == .lockedOut(remainingSeconds: 30))
    time.advance(by: 30)
    #expect(try await pin.remainingWaitSeconds() == 0)
    #expect(try await pin.verify(goodPIN) == .correct)
    #expect(try await pin.verify("000006") == .wrong(remainingTries: 4))
}

@Test func waitsGrowAcrossGroupsOfFiveAndARecreatedActorKeepsTheCurrentWait() async throws {
    let storage = InMemoryKeyStorage()
    let time = FakeTime()
    let pin = DoorPIN(keyStorage: storage, time: time)
    try await pin.set(goodPIN)
    for count in 1...25 {
        let wrong = String(format: "%06d", count)
        let result = try await pin.verify(wrong)
        if count % 5 != 0 {
            #expect(result == .wrong(remainingTries: 5 - count % 5))
        }
        if count == 5 { #expect(result == .lockedOut(remainingSeconds: 60)); time.advance(by: 60) }
        if count == 10 { #expect(result == .lockedOut(remainingSeconds: 300)); time.advance(by: 300) }
        if count == 15 { #expect(result == .lockedOut(remainingSeconds: 900)); time.advance(by: 900) }
        if count == 20 {
            #expect(result == .lockedOut(remainingSeconds: 3600))
            time.advance(by: 120)
            let restarted = DoorPIN(keyStorage: storage, time: time)
            #expect(try await restarted.remainingWaitSeconds() == 3480)
            time.advance(by: -7200)
            #expect(try await restarted.remainingWaitSeconds() == 3600)
            time.advance(by: 3600)
        }
        if count == 25 { #expect(result == .lockedOut(remainingSeconds: 3600)) }
    }
}

@Test func aRightPinClearsTheWrongCountBeforeTheWait() async throws {
    let pin = DoorPIN(keyStorage: InMemoryKeyStorage(), time: FakeTime())
    try await pin.set(goodPIN)
    #expect(try await pin.verify("000001") == .wrong(remainingTries: 4))
    #expect(try await pin.verify("000002") == .wrong(remainingTries: 3))
    #expect(try await pin.verify("000003") == .wrong(remainingTries: 2))
    #expect(try await pin.verify(goodPIN) == .correct)
    #expect(try await pin.verify("000004") == .wrong(remainingTries: 4))
    #expect(try await pin.verify("000005") == .wrong(remainingTries: 3))
    #expect(try await pin.verify("000006") == .wrong(remainingTries: 2))
    #expect(try await pin.verify("000007") == .wrong(remainingTries: 1))
    #expect(try await pin.verify("000008") == .lockedOut(remainingSeconds: 60))
}

@Test func wrongCountAndWaitSurviveARestart() async throws {
    let storage = InMemoryKeyStorage()
    let time = FakeTime()
    let first = DoorPIN(keyStorage: storage, time: time)
    try await first.set(goodPIN)
    _ = try await first.verify("000001")
    _ = try await first.verify("000002")
    _ = try await first.verify("000003")

    let restarted = DoorPIN(keyStorage: storage, time: time)
    #expect(try await restarted.verify("000004") == .wrong(remainingTries: 1))
    #expect(try await restarted.verify("000005") == .lockedOut(remainingSeconds: 60))

    time.advance(by: 15)
    let afterRestart = DoorPIN(keyStorage: storage, time: time)
    #expect(try await afterRestart.remainingWaitSeconds() == 45)
    #expect(try await afterRestart.verify(goodPIN) == .lockedOut(remainingSeconds: 45))
}

@Test func movingTheClockBackDoesNotShortenTheWait() async throws {
    let storage = InMemoryKeyStorage()
    let time = FakeTime()
    let pin = DoorPIN(keyStorage: storage, time: time)
    try await pin.set(goodPIN)
    for wrong in ["000001", "000002", "000003", "000004"] {
        _ = try await pin.verify(wrong)
    }
    #expect(try await pin.verify("000005") == .lockedOut(remainingSeconds: 60))

    time.advance(by: -3600)
    #expect(try await pin.remainingWaitSeconds() == 60)
    #expect(try await pin.verify(goodPIN) == .lockedOut(remainingSeconds: 60))

    let restarted = DoorPIN(keyStorage: storage, time: time)
    #expect(try await restarted.remainingWaitSeconds() == 60)
    #expect(try await restarted.verify(goodPIN) == .lockedOut(remainingSeconds: 60))

    time.advance(by: 59)
    #expect(try await restarted.remainingWaitSeconds() == 1)
    #expect(try await restarted.verify(goodPIN) == .lockedOut(remainingSeconds: 1))
    time.advance(by: 1)
    #expect(try await restarted.verify(goodPIN) == .correct)
}

@Test func changeIsLockedOutToo() async throws {
    let time = FakeTime()
    let pin = DoorPIN(keyStorage: InMemoryKeyStorage(), time: time)
    try await pin.set(goodPIN)
    for wrong in ["000001", "000002", "000003", "000004"] {
        _ = try await pin.verify(wrong)
    }
    #expect(try await pin.verify("000005") == .lockedOut(remainingSeconds: 60))
    #expect(try await pin.change(from: goodPIN, to: "918273") == .lockedOut(remainingSeconds: 60))
    time.advance(by: 60)
    #expect(try await pin.change(from: goodPIN, to: "918273") == .changed)
    #expect(try await pin.verify("918273") == .correct)
}

@Test func verifyRefusesOutOfRangeLengthsWithoutCounting() async throws {
    let pin = DoorPIN(keyStorage: InMemoryKeyStorage(), time: FakeTime())
    try await pin.set(goodPIN)
    for bad in ["", "123", "1234567890123", "abcdef"] {
        await #expect(throws: DoorPINError.invalidLength) {
            _ = try await pin.verify(bad)
        }
    }
    #expect(try await pin.verify("000001") == .wrong(remainingTries: 4))
}
