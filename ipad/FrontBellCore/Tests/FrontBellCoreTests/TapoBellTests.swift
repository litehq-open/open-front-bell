import Foundation
import Testing
@testable import FrontBellCore

@Suite("The H100 bell")
struct TapoBellTests {

    @Test("load reads the bell's own details and sounds")
    func loadDetails() async throws {
        let server = try PretendH100(
            name: "Front Desk", sounds: ["Alarm 1", "Doorbell Ring 4"])
        defer { server.stop() }
        let address = try #require(server.tapoAddress)
        let bell = try await TapoBell.load(
            address: address, account: TapoTestValues.account,
            transport: URLSessionTapoTransport())

        #expect(await bell.name == "Front Desk")
        #expect(await bell.id == PretendH100.defaultDeviceID)
        #expect(await bell.model == "H100(AU)")
        #expect(await bell.firmware == "1.7.10")
        #expect(await bell.signal == 3)
        #expect(await bell.info.rssi == -48)
        #expect(await bell.isRinging == false)
        #expect(await bell.sounds == ["Alarm 1", "Doorbell Ring 4"])
        #expect(await bell.address == address)
    }

    @Test("the standard 19 sounds are used when the bell does not list them")
    func fallbackSounds() async throws {
        let server = try PretendH100(sounds: [])
        defer { server.stop() }
        let address = try #require(server.tapoAddress)
        let bell = try await TapoBell.load(
            address: address, account: TapoTestValues.account,
            transport: URLSessionTapoTransport())
        let sounds = await bell.sounds
        #expect(sounds.count == 19)
        #expect(sounds == TapoBell.standardSounds)
        #expect(sounds.contains("Doorbell Ring 1"))
        #expect(sounds.contains("Phone Ring"))
    }

    @Test("ring sends the chosen sound, volume and seconds, and stop clears it")
    func ringAndStop() async throws {
        let server = try PretendH100()
        defer { server.stop() }
        let address = try #require(server.tapoAddress)
        let bell = try await TapoBell.load(
            address: address, account: TapoTestValues.account,
            transport: URLSessionTapoTransport())

        try await bell.ring(sound: "Doorbell Ring 3", volume: .high, seconds: 5)
        #expect(await bell.isRinging)
        #expect(server.isInAlarm)
        #expect(server.plays == [
            PretendH100.PlayCall(
                sound: "Doorbell Ring 3", volume: "high", seconds: 5),
        ])
        let firstRefresh = try await bell.refresh()
        #expect(firstRefresh.isRinging)
        #expect(await bell.isRinging)

        try await bell.stop()
        #expect(await bell.isRinging == false)
        #expect(!server.isInAlarm)
        #expect(server.methods.contains("stop_alarm"))
        let secondRefresh = try await bell.refresh()
        #expect(secondRefresh.isRinging == false)

        try await bell.ring(sound: "Alarm 1", volume: .mute, seconds: 1)
        #expect(server.plays.last == PretendH100.PlayCall(
            sound: "Alarm 1", volume: "mute", seconds: 1))

        try await bell.ring(sound: "Alarm 1", volume: .normal)
        #expect(server.plays.last == PretendH100.PlayCall(
            sound: "Alarm 1", volume: "normal", seconds: 10))

        try await bell.ring(sound: "", volume: .low, seconds: 1)
        #expect(server.plays.last == PretendH100.PlayCall(
            sound: nil, volume: "low", seconds: 1))

        let attempts = server.playAttemptCount
        for seconds in [-1, 0, 61] {
            await expectTapoError(.refused) {
                try await bell.ring(sound: "Alarm 1", volume: .normal, seconds: seconds)
            }
        }
        #expect(server.playAttemptCount == attempts)
    }

    @Test("in_alarm is true only for the bell that was rung")
    func twoBellsAlarmState() async throws {
        let front = try PretendH100(
            deviceID: "00000000000000000000000000000001", name: "Front Desk")
        let back = try PretendH100(
            deviceID: "00000000000000000000000000000002", name: "Back Office")
        defer { front.stop(); back.stop() }
        let transport = URLSessionTapoTransport()
        let frontBell = try await TapoBell.load(
            address: try #require(front.tapoAddress),
            account: TapoTestValues.account, transport: transport)
        let backBell = try await TapoBell.load(
            address: try #require(back.tapoAddress),
            account: TapoTestValues.account, transport: transport)

        try await frontBell.ring(sound: "Doorbell Ring 1", volume: .normal)
        #expect(front.isInAlarm)
        #expect(!back.isInAlarm)
        let frontInfo = try await frontBell.refresh()
        #expect(frontInfo.isRinging)
        let backInfo = try await backBell.refresh()
        #expect(backInfo.isRinging == false)
        #expect(await backBell.isRinging == false)

        try await backBell.ring(sound: "Doorbell Ring 2", volume: .normal)
        #expect(front.isInAlarm)
        #expect(back.isInAlarm)

        try await frontBell.stop()
        #expect(!front.isInAlarm)
        #expect(back.isInAlarm)

        try await backBell.stop()
        #expect(!back.isInAlarm)
    }

    @Test("load reports wrong sign-in, a locked bell and a missing bell")
    func loadErrors() async throws {
        let server = try PretendH100()
        defer { server.stop() }
        let address = try #require(server.tapoAddress)
        await expectTapoError(.wrongSignIn) {
            _ = try await TapoBell.load(
                address: address, account: TapoTestValues.wrongAccount,
                transport: URLSessionTapoTransport())
        }

        server.setMode(.tpapOnly)
        await expectTapoError(.locked) {
            _ = try await TapoBell.load(
                address: address, account: TapoTestValues.account,
                transport: URLSessionTapoTransport())
        }

        let closed = try PretendH100()
        let closedAddress = try #require(closed.tapoAddress)
        closed.stop()
        await expectTapoError(.notReachable) {
            _ = try await TapoBell.load(
                address: closedAddress, account: TapoTestValues.account,
                transport: URLSessionTapoTransport(), timeout: 0.5)
        }
    }
}
