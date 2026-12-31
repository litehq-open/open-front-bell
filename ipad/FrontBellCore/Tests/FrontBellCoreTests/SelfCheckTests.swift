import Foundation
import Testing
@testable import FrontBellCore

private let version = AppVersion(version: "1.0", build: "57")
private let reportKeys: Set<String> = [
    "time", "version", "build", "companies", "companiesWithoutBell", "pinSet",
    "bellAccountSaved", "waitingDetails", "lastContact", "bells",
]

private func temporaryDirectory() -> URL {
    FileManager.default.temporaryDirectory
        .appendingPathComponent("front-bell-self-check-\(UUID().uuidString)", isDirectory: true)
}

private func input(
    companies: [Company] = [], isConnected: Bool = false, waitingDetails: Bool = false, lastContact: Date? = nil
) -> SelfCheckInput {
    SelfCheckInput(
        companies: companies, isConnected: isConnected, pinSet: true, bellAccountSaved: true,
        waitingDetails: waitingDetails, lastContact: lastContact
    )
}

private func object(at url: URL) throws -> [String: Any] {
    try #require(try JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [String: Any])
}

@Suite("The self-check file")
struct SelfCheckFileTests {
    @Test("the file holds exactly the listed facts")
    func exactFacts() async throws {
        let directory = temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let start = Date(timeIntervalSince1970: 1_800_000_000)
        let companies = [
            Company(id: "1", name: "Marlow Law", bellID: "bell-a"),
            Company(id: "2", name: "Kauri Accounting"),
            Company(id: "3", name: "Bridge Physio", bellID: ""),
            Company(id: "4", name: "Mason & Lee", bellID: "bell-b"),
            Company(id: "5", name: "Harbour Legal", bellID: "bell-a"),
        ]
        let check = SelfCheck(
            version: version, directory: directory, time: FakeTime(start: start),
            read: { input(companies: companies, isConnected: true, waitingDetails: true, lastContact: start) },
            askBell: { if $0 == "bell-b" { throw TapoBellError.notReachable } }
        )

        let result = try #require(await check.check())
        let url = OwnSetupStore(directory: directory).fileURL.deletingLastPathComponent()
            .appendingPathComponent("self-check.json")
        let json = try object(at: url)

        #expect(Set(json.keys) == reportKeys)
        #expect(json["time"] as? String == "2027-01-15T08:00:00Z")
        #expect(json["lastContact"] as? String == "2027-01-15T08:00:00Z")
        #expect(json["version"] as? String == "1.0")
        #expect(json["build"] as? String == "57")
        #expect(json["companies"] as? Int == 5)
        #expect(json["companiesWithoutBell"] as? Int == 2)
        #expect(json["pinSet"] as? Bool == true)
        #expect(json["bellAccountSaved"] as? Bool == true)
        #expect(json["waitingDetails"] as? Bool == true)
        let bells = try #require(json["bells"] as? [[String: Any]])
        #expect(bells.map { $0["id"] as? String } == ["bell-a", "bell-b"])
        #expect(bells.map { $0["answered"] as? Bool } == [true, false])
        for bell in bells {
            #expect(Set(bell.keys) == ["id", "source", "answered", "milliseconds"])
            #expect(bell["source"] as? String == "connected")
            #expect(try #require(bell["milliseconds"] as? Int) >= 0)
        }
        #expect(await check.savedReport() == result.report)
    }

    @Test("an iPad on its own says so, with no contact written as null")
    func ownSetup() async throws {
        let directory = temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let check = SelfCheck(
            version: version, directory: directory,
            read: { input(companies: [Company(id: "1", name: "Marlow Law", bellID: "bell-a")], lastContact: Date()) },
            askBell: { _ in }
        )
        await check.check()
        let json = try object(at: check.fileURL)
        #expect(Set(json.keys) == reportKeys)
        #expect(json["lastContact"] is NSNull)
        #expect((json["bells"] as? [[String: Any]])?.first?["source"] as? String == "own")
    }

    @Test("the last contact outlives a restart without a connection")
    func lastContactAfterRestart() async throws {
        let directory = temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let contact = Date(timeIntervalSince1970: 1_800_000_000)
        let first = SelfCheck(
            version: version, directory: directory,
            read: { input(isConnected: true, lastContact: contact) }, askBell: { _ in })
        await first.check()
        let second = SelfCheck(
            version: version, directory: directory, read: { input(isConnected: true) }, askBell: { _ in })
        #expect(await second.check()?.report.lastContact == contact)
        let own = SelfCheck(version: version, directory: directory, read: { input() }, askBell: { _ in })
        #expect(await own.check()?.report.lastContact == nil)
    }

    @Test("the file is written at the start and replaced every five minutes")
    func startAndTick() async throws {
        let directory = temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let start = Date(timeIntervalSince1970: 1_800_000_000)
        let clock = FakeClock(start)
        let reads = LockedBox(0)
        let check = SelfCheck(
            version: version, directory: directory, time: clock,
            read: {
                reads.update { $0 += 1 }
                return input(companies: Array(repeating: Company(id: "1", name: "Marlow Law"), count: reads.get()))
            },
            askBell: { _ in }
        )
        let run = Task { await check.run() }
        defer { run.cancel() }

        #expect(await waitForReport(check) { $0.time == start && $0.companies == 1 })
        try await Task.sleep(for: .milliseconds(50))
        clock.advance(by: 299)
        try await Task.sleep(for: .milliseconds(50))
        #expect(reads.get() == 1)
        clock.advance(by: 1)
        #expect(await waitForReport(check) { $0.time == start.addingTimeInterval(300) && $0.companies == 2 })
        #expect(try FileManager.default.contentsOfDirectory(atPath: directory.path) == ["self-check.json"])
    }

    @Test("the checks end when the app model is gone")
    func endsWithoutModel() async {
        let directory = temporaryDirectory()
        let check = SelfCheck(version: version, directory: directory, read: { nil }, askBell: { _ in })
        await check.run()
        #expect(!FileManager.default.fileExists(atPath: check.fileURL.path))
    }

    private func waitForReport(
        _ check: SelfCheck, _ matches: (SelfCheckReport) -> Bool
    ) async -> Bool {
        for _ in 0..<200 {
            if let report = await check.savedReport(), matches(report) { return true }
            try? await Task.sleep(for: .milliseconds(10))
        }
        return false
    }

    @Test("no secret, address or visitor detail reaches the file or the screen")
    func noSecrets() async throws {
        let directory = temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let pinText = "395827"
        let systemKey = "sample-system-key-0123456789abcdef"
        let visitor = VisitorDetails(
            companyID: "1", leftAt: Date(), name: "Sample Visitor", phone: "021 555 0100",
            email: "visitor@harbour.example", message: "Parcel for the second floor"
        )
        let storage = InMemoryKeyStorage()
        try TapoTestValues.account.save(to: storage)
        let pin = DoorPIN(keyStorage: storage)
        try await pin.set(pinText)
        let link = DeviceLinkRecord(address: "system.example", doorName: "Side door", key: systemKey)
        try storage.save(JSONEncoder().encode(link), for: .deviceLink)
        let outbox = DetailsOutbox(keyStorage: storage, directory: directory)
        try await outbox.add(visitor)
        let server = try PretendH100(name: "Front Desk")
        defer { server.stop() }
        let address = try #require(server.tapoAddress)
        let account = TapoTestValues.account
        try await BellFinder(account: account, keyStorage: storage)
            .remember(bellID: server.deviceID, address: address)
        let probe = BellProbe(keyStorage: storage)
        let companies = [
            Company(id: "1", name: "Marlow Law", bellID: server.deviceID),
            Company(id: "2", name: "Kauri Accounting"),
        ]
        let check = SelfCheck(
            version: version, directory: directory,
            read: {
                SelfCheckInput(
                    companies: companies, isConnected: true,
                    pinSet: (try? await pin.isSet()) ?? false,
                    bellAccountSaved: (try? TapoAccount.load(from: storage)) != nil,
                    waitingDetails: await outbox.waitingCount > 0, lastContact: Date())
            },
            askBell: { try await probe.ask(bellID: $0) }
        )

        let result = try #require(await check.check())
        #expect(result.report.pinSet && result.report.bellAccountSaved && result.report.waitingDetails)
        #expect(result.report.bells.map(\.answered) == [true])
        let file = try String(contentsOf: check.fileURL, encoding: .utf8)
        let words = SelfCheckWords.lines(result, timeZone: .gmt)
            + result.report.bells.flatMap { [SelfCheckWords.bellTitle($0, in: result), SelfCheckWords.bellLine($0)] }
        var secrets = [
            pinText, systemKey, "system.example", "Side door", TapoTestValues.email, TapoTestValues.password,
            TapoTestValues.accountHashHex, account.storedHash.base64EncodedString(), server.host, address.description,
            visitor.name, "021 555 0100", "visitor@harbour.example", "Parcel for the second floor", "@",
        ]
        for key in SecretKey.allCases {
            if let data = try storage.load(key) {
                secrets.append(data.base64EncodedString())
                if let text = String(data: data, encoding: .utf8) { secrets.append(text) }
            }
        }
        for secret in secrets {
            #expect(!file.contains(secret))
            #expect(!words.joined(separator: "\n").contains(secret))
        }
        // The file does not even name the companies.
        #expect(!file.contains("Marlow Law") && !file.contains("Kauri Accounting"))
        #expect(Set(try object(at: check.fileURL).keys) == reportKeys)
    }
}

@Suite("Asking a bell without ringing it", .serialized)
struct BellProbeTests {
    private func probe(for server: PretendH100, account: TapoAccount = TapoTestValues.account) async throws -> BellProbe {
        let storage = InMemoryKeyStorage()
        try account.save(to: storage)
        try await BellFinder(account: account, keyStorage: storage)
            .remember(bellID: server.deviceID, address: try #require(server.tapoAddress))
        return BellProbe(keyStorage: storage)
    }

    private func check(_ probe: BellProbe, bellID: String) async throws -> SelfCheckReport.Bell {
        let directory = temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let check = SelfCheck(
            version: version, directory: directory,
            read: { input(companies: [Company(id: "1", name: "Marlow Law", bellID: bellID)]) },
            askBell: { try await probe.ask(bellID: $0) }
        )
        return try #require(await check.check()?.report.bells.first)
    }

    @Test("a bell that answers is asked anew each time, on one session, and never rung")
    func answers() async throws {
        let server = try PretendH100()
        defer { server.stop() }
        let probe = try await probe(for: server)
        let first = try await check(probe, bellID: server.deviceID)
        #expect(first.answered)
        #expect(first.id == server.deviceID)
        #expect(first.milliseconds >= 0)
        #expect(try await check(probe, bellID: server.deviceID).answered)
        #expect(server.handshake1Requests == 1)
        #expect(server.methods == ["get_device_info", "get_device_info"])
        #expect(server.playAttemptCount == 0)
        #expect(!server.isInAlarm)
    }

    @Test("a check leaves a ringing bell ringing")
    func keepsRinging() async throws {
        let server = try PretendH100()
        defer { server.stop() }
        let storage = InMemoryKeyStorage()
        let account = TapoTestValues.account
        try account.save(to: storage)
        let finder = BellFinder(account: account, keyStorage: storage)
        try await finder.remember(bellID: server.deviceID, address: try #require(server.tapoAddress))
        let ringer = TapoRinger(account: account, finder: finder)
        #expect(await ringer.ring(bellID: server.deviceID, timeout: .seconds(10)) == .rang)
        try await BellProbe(keyStorage: storage).ask(bellID: server.deviceID)
        #expect(server.isInAlarm)
        #expect(server.playAttemptCount == 1)
        #expect(!server.methods.contains("stop_alarm"))
    }

    @Test("a bell that refuses the account did not answer")
    func refuses() async throws {
        let server = try PretendH100()
        defer { server.stop() }
        let bell = try await check(probe(for: server, account: TapoTestValues.wrongAccount), bellID: server.deviceID)
        #expect(!bell.answered)
        #expect(server.playAttemptCount == 0)
    }

    @Test("a bell that lost its power did not answer, though it was signed in before")
    func missing() async throws {
        let server = try PretendH100()
        let probe = try await probe(for: server)
        #expect(try await check(probe, bellID: server.deviceID).answered)
        server.stop()
        #expect(try await !check(probe, bellID: server.deviceID).answered)
        #expect(try await !check(probe, bellID: "never-found").answered)
    }

    @Test("another bell at the saved address is not taken for this one")
    func otherBell() async throws {
        let server = try PretendH100()
        defer { server.stop() }
        let storage = InMemoryKeyStorage()
        try TapoTestValues.account.save(to: storage)
        try await BellFinder(account: TapoTestValues.account, keyStorage: storage)
            .remember(bellID: "moved-bell", address: try #require(server.tapoAddress))
        #expect(try await !check(BellProbe(keyStorage: storage), bellID: "moved-bell").answered)
    }
}

@Suite("The check screen")
struct SelfCheckScreenTests {
    private func result(
        companies: Int = 3, without: [String] = [], pin: Bool = true, account: Bool = true,
        waiting: Bool = false, contact: Date? = nil, bells: [SelfCheckReport.Bell] = [], names: [String: [String]] = [:]
    ) -> SelfCheckResult {
        SelfCheckResult(
            report: SelfCheckReport(
                time: Date(timeIntervalSince1970: 0), version: version, companies: companies,
                companiesWithoutBell: without.count, pinSet: pin, bellAccountSaved: account,
                waitingDetails: waiting, lastContact: contact, bells: bells),
            namesWithoutBell: without, namesByBell: names)
    }

    @Test("the facts are said in plain words")
    func words() {
        #expect(SelfCheckWords.lines(
            result(without: ["Marlow Law", "Bridge Physio"], contact: Date(timeIntervalSince1970: 1_800_000_000)),
            timeZone: .gmt
        ) == [
            "Version 1.0 (build 57)", "3 companies", "No bell: Marlow Law, Bridge Physio", "A PIN is set",
            "A bell account is saved", "No visitor details are waiting",
            "Last contact with the connected system: 15 January 2027 at 8:00am",
        ])
        #expect(SelfCheckWords.lines(result(companies: 1, pin: false, account: false, waiting: true), timeZone: .gmt) == [
            "Version 1.0 (build 57)", "1 company", "Every company has a bell", "No PIN is set",
            "No bell account is saved", "Visitor details are waiting to be sent", "No contact with a connected system",
        ])
        #expect(SelfCheckWords.lines(result(companies: 0), timeZone: .gmt)[2] == "No companies are set up yet")
    }

    @Test("each bell says whose it is, whether it answered and how fast")
    func bellWords() {
        let own = SelfCheckReport.Bell(id: "bell-a", source: .own, answered: true, milliseconds: 84)
        let connected = SelfCheckReport.Bell(id: "bell-b", source: .connected, answered: false, milliseconds: 5000)
        let result = result(bells: [own, connected], names: ["bell-a": ["Marlow Law", "Harbour Legal"]])
        #expect(SelfCheckWords.bellTitle(own, in: result) == "Marlow Law, Harbour Legal")
        #expect(SelfCheckWords.bellLine(own) == "Own bell. It answered in 84 milliseconds.")
        #expect(SelfCheckWords.bellLine(connected)
            == "Bell from the connected system. It did not answer after 5000 milliseconds.")
    }

    @Test("checking never rings, and a test rings that bell only")
    @MainActor func ringTest() async {
        let clock = FakeClock(Date(timeIntervalSince1970: 0))
        let bell = FakeBell()
        let sample = result()
        let model = SelfCheckModel(bell: bell, time: clock, check: { sample })
        await model.check()
        #expect(model.result == sample)
        #expect(await bell.calls.isEmpty)

        model.ringTest("bell-b")
        #expect(model.isRinging("bell-b") && !model.isRinging("bell-a"))
        #expect(model.testWords("bell-b") == "Ringing now.")
        #expect(model.testWords("bell-a") == nil)
        model.ringTest("bell-a")
        await until { await bell.calls.count == 1 }
        #expect(await bell.calls.map(\.bellID) == ["bell-b"])

        model.stopTest()
        #expect(!model.isRinging)
        await until { await bell.stopCalls.count == 1 }
        #expect(await bell.stopCalls == ["bell-b"])

        model.ringTest("bell-a")
        await until { await bell.calls.count == 2 }
        #expect(await bell.calls.map(\.bellID) == ["bell-b", "bell-a"])
    }

    @Test("a test says whether the bell rang")
    @MainActor func outcomes() async {
        let clock = FakeClock(Date(timeIntervalSince1970: 0))
        let silent = SelfCheckModel(bell: FakeBell(outcome: .failed), time: clock, check: { nil })
        silent.ringTest("bell-a")
        await until { await silent.testWords("bell-a") == "The bell did not ring." }
        #expect(silent.testWords("bell-a") == "The bell did not ring.")

        let bell = FakeBell()
        let model = SelfCheckModel(bell: bell, time: clock, check: { nil })
        model.ringTest("bell-a")
        await until { await bell.calls.count == 1 }
        for _ in 0..<20 where model.isRinging {
            try? await Task.sleep(for: .milliseconds(20))
            clock.advance(by: 2)
        }
        #expect(model.testWords("bell-a") == "The bell rang.")
    }

    private func until(_ condition: @Sendable () async -> Bool) async {
        for _ in 0..<200 {
            if await condition() { return }
            try? await Task.sleep(for: .milliseconds(10))
        }
    }
}

@Suite("Version, contact and the saved set-up")
struct SelfCheckSupportTests {
    @Test("the version text comes from the bundle's values")
    func versionText() {
        let info = ["CFBundleShortVersionString": "1.0", "CFBundleVersion": "57"]
        #expect(AppVersion(info: info).words == "Version 1.0 (build 57)")
        #expect(AppVersion(info: nil).words == "Version unknown (build unknown)")
    }

    @Test("only a good answer counts as contact, and every reply passes unchanged")
    func contact() async throws {
        let request = HTTPRequest(url: try #require(URL(string: "https://system.example/health")), method: "POST")
        for (status, counts) in [(200, true), (204, true), (304, true), (401, false), (500, false)] {
            let contact = SystemContact()
            let time = FakeTime()
            let transport = ContactNotingTransport(
                base: FakeTransport { _ in reply(status, json: "sample") }, contact: contact, time: time)
            let answer = try await transport.execute(request, timeout: 1)
            #expect(answer.status == status && answer.body == Data("sample".utf8))
            #expect(contact.last == (counts ? time.now() : nil))
        }
        let contact = SystemContact()
        let down = ContactNotingTransport(base: FakeTransport { _ in throw SystemError.unavailable }, contact: contact)
        await #expect(throws: SystemError.unavailable) { try await down.execute(request, timeout: 1) }
        #expect(contact.last == nil)
    }

    @Test("a set-up saved by the version before this one still opens, unchanged")
    func savedSetupOpens() async throws {
        let directory = temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let saved = Data(##"{"version":1,"buildingName":"Harbour House","color":"#0F6B4C","timeZone":"Pacific\/Auckland","companies":[{"id":"one","name":"Marlow Law","where":"Suite 1","bell_id":"bell-a"},{"id":"two","name":"Kauri Accounting"}],"hours":[{"day":"mon","from":"08:00","to":"17:00"}],"closedDates":["2027-01-01"],"mostShown":12,"mostVisitedIDs":["one"],"waitSeconds":45,"ringSeconds":10}"##.utf8)
        let store = OwnSetupStore(directory: directory)
        try saved.write(to: store.fileURL)

        let check = SelfCheck(
            version: version, directory: directory,
            read: { input(companies: await store.setup?.companies ?? []) }, askBell: { _ in })
        let report = try #require(await check.check()?.report)

        let setup = try #require(await store.setup)
        #expect(setup.buildingName == "Harbour House")
        #expect(setup.ringSeconds == 10)
        #expect(setup.companies.first?.bellID == "bell-a")
        #expect(report.companies == 2 && report.companiesWithoutBell == 1)
        #expect(try Data(contentsOf: store.fileURL) == saved)
        #expect(!FileManager.default.fileExists(atPath: store.asideURL.path))
    }
}

#if os(macOS)
@Suite("The build number")
struct BuildNumberTests {
    @Test("it is the number of commits, and 1 without git or without the whole history")
    func buildNumber() async throws {
        let directory = temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let bin = directory.appendingPathComponent("whole/ipad/bin", isDirectory: true)
        try FileManager.default.createDirectory(at: bin, withIntermediateDirectories: true)
        let script = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .appendingPathComponent("../../../bin/build").standardizedFileURL
        try FileManager.default.copyItem(at: script, to: bin.appendingPathComponent("build"))
        let whole = directory.appendingPathComponent("whole")
        #expect(try await run("ipad/bin/build", "--build-number", in: whole) == "1")

        try await run("git", "init", "-q", in: whole)
        try await run("git", "add", "ipad", in: whole)
        for number in 1...3 {
            try await run(
                "git", "-c", "user.name=Sample", "-c", "user.email=sample@harbour.example",
                "-c", "commit.gpgsign=false", "commit", "-q", "--allow-empty", "-m", "Change \(number)", in: whole)
        }
        #expect(try await run("ipad/bin/build", "--build-number", in: whole) == "3")

        try await run("git", "clone", "-q", "--depth", "1", whole.absoluteString, "shallow", in: directory)
        #expect(try await run("ipad/bin/build", "--build-number", in: directory.appendingPathComponent("shallow")) == "1")
    }

    /// Waits on a thread of its own, so the other tests keep theirs.
    @discardableResult
    private func run(_ arguments: String..., in directory: URL) async throws -> String {
        let (output, status) = try await withCheckedThrowingContinuation { continuation in
            Thread.detachNewThread {
                continuation.resume(with: Result { try Self.launch(arguments, in: directory) })
            }
        }
        #expect(status == 0, "\(arguments)")
        return output
    }

    private static func launch(_ arguments: [String], in directory: URL) throws -> (String, Int32) {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/env")
        process.arguments = arguments
        process.currentDirectoryURL = directory
        process.environment = ProcessInfo.processInfo.environment.filter { !$0.key.hasPrefix("GIT_") }
        let output = Pipe()
        process.standardOutput = output
        process.standardError = FileHandle.nullDevice
        try process.run()
        let data = output.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        let text = String(decoding: data, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
        return (text, process.terminationStatus)
    }
}
#endif
