import Foundation
import FrontBellCore
import Testing
@testable import OpenFrontBell

struct AppSupportTests {
    private let auckland = TimeZone(identifier: "Pacific/Auckland")!

    private func date(_ text: String) -> Date {
        ISO8601DateFormatter().date(from: text)!
    }

    @Test func companiesAreInNameOrder() {
        let names = Formatting.sortedCompanies(Samples.settings.companies).map(\.name)
        #expect(names == [
            "Bridge Physio",
            "Harbour Legal",
            "Kauri Accounting",
            "Marlow Law",
            "Mason & Lee",
            "Northlight Studio",
        ])
    }

    @Test func cardLabelSaysRingAndWhere() {
        let marlow = Company(id: "marlow-law", name: "Marlow Law", whereToFind: "Level 1, Suite 2", bellID: "bell-marlow-law")
        #expect(Formatting.cardLabel(marlow) == "Ring Marlow Law, Level 1, Suite 2")
        let bare = Company(id: "x", name: "Northlight Studio")
        #expect(Formatting.cardLabel(bare) == "Ring Northlight Studio")
    }

    @Test func closedCardLabelLeavesRingOut() {
        let marlow = Company(id: "marlow-law", name: "Marlow Law", whereToFind: "Level 1, Suite 2")
        #expect(Formatting.cardLabel(marlow, ringing: false) == "Marlow Law, Level 1, Suite 2")
        let bare = Company(id: "x", name: "Northlight Studio")
        #expect(Formatting.cardLabel(bare, ringing: false) == "Northlight Studio")
    }

    @Test func searchMatchesNameOnly() {
        let marlow = Company(id: "marlow-law", name: "Marlow Law", whereToFind: "Level 1, Suite 2")
        #expect(Formatting.matches(marlow, query: ""))
        #expect(Formatting.matches(marlow, query: "   "))
        #expect(Formatting.matches(marlow, query: "marlow"))
        #expect(Formatting.matches(marlow, query: "LAW"))
        #expect(!Formatting.matches(marlow, query: "suite 2"))
        #expect(!Formatting.matches(marlow, query: "level"))
        #expect(!Formatting.matches(marlow, query: "physio"))
    }

    @Test func timeIsTwelveHourInTheDoorZone() {
        #expect(Formatting.timeString(date("2026-01-04T20:41:00Z"), timeZone: auckland) == "9:41am")
        #expect(Formatting.timeString(date("2026-01-04T06:00:00Z"), timeZone: auckland) == "7:00pm")
        #expect(Formatting.timeString(date("2026-01-04T19:00:00Z"), timeZone: auckland) == "8:00am")
        #expect(Formatting.timeString(date("2026-01-04T00:05:00Z"), timeZone: auckland) == "1:05pm")
        #expect(Formatting.timeString(date("2026-01-04T11:00:00Z"), timeZone: auckland) == "12:00am")
    }

    @Test func nextOpeningNamesTheDayAndTime() {
        // Sunday 7:00pm in Auckland; the door opens again on Monday at 8:00am.
        let closed = date("2026-01-04T06:00:00Z")
        let hours = DoorHours(settings: Samples.settings, at: closed)
        #expect(!hours.mayRing)
        #expect(Formatting.nextOpenText(nextOpen: hours.nextOpen, timeZone: auckland) == "Open again Monday at 8:00am.")
        #expect(Formatting.nextOpenText(nextOpen: nil, timeZone: auckland) == "Please come back later.")
    }

    @Test func launchArgumentsDriveThePretendBellAndFixedTime() {
        let options = LaunchOptions.parse([
            "--samples", "--companies", "30", "--bell", "failed", "--answer", "cannot-come",
            "--wait", "2", "--time", "2026-01-04T20:41:00Z",
        ])
        #expect(options.useSamples)
        #expect(options.companyCount == 30)
        #expect(options.bell == .failed)
        #expect(options.answer == .cannotCome)
        #expect(options.waitSeconds == 2)
        #expect(options.startTime == date("2026-01-04T20:41:00Z"))
    }

    @Test func noAnimationsLaunchArgumentIsDebugOnlyAndDefaultsToFalse() {
        #expect(LaunchOptions.parse(["--no-animations"]).noAnimations)
        #expect(!LaunchOptions.parse([]).noAnimations)
        #expect(!AppLaunch.standard.noAnimations)
    }

    @Test func holdClockStopsTheDoorClock() async throws {
        let start = date("2026-01-04T20:41:00Z")
        let arguments = ["--samples", "--hold-clock", "--bell-delay", "1", "--time", "2026-01-04T20:41:00Z"]
        let options = LaunchOptions.parse(arguments)
        #expect(options.holdClock)
        #expect(options.bellDelaySeconds == 1)
        let configuration = options.configuration
        #expect(configuration.waitSeconds == Samples.waitSeconds)
        let held = try #require(configuration.time as? HeldTime)
        #expect(held.now() == start)
        held.forward(by: 45)
        #expect(configuration.time.now() == start.addingTimeInterval(45))

        #expect(!LaunchOptions.parse(["--samples"]).holdClock)
        #expect(LaunchOptions.parse(["--samples"]).heldTime() == nil)
        #expect(LaunchOptions.parse(["--bell-delay", "3"]).bellDelaySeconds == 0)
    }

    @Test func companyCountIsOnlyOneToThirty() {
        #expect(LaunchOptions.parse(["--companies", "1"]).companyCount == 1)
        #expect(LaunchOptions.parse(["--companies", "30"]).companyCount == 30)
        #expect(LaunchOptions.parse(["--companies", "0"]).companyCount == nil)
        #expect(LaunchOptions.parse(["--companies", "31"]).companyCount == nil)
        #expect(LaunchOptions.parse(["--companies", "many"]).companyCount == nil)
        #expect(LaunchOptions.parse(["--companies"]).companyCount == nil)
        #expect(LaunchOptions.parse([]).companyCount == nil)
    }

    @Test func companiesArgumentChangesTheSampleSettings() {
        let defaultSettings = LaunchOptions.parse(["--samples"]).configuration.settings
        #expect(defaultSettings?.companies.count == 6)
        #expect(defaultSettings?.notice == nil)
        let one = LaunchOptions.parse(["--samples", "--companies", "1"]).configuration.settings
        #expect(one?.companies.count == 1)
        let thirteen = LaunchOptions.parse(["--samples", "--companies", "13"]).configuration.settings
        #expect(thirteen?.companies.count == 13)
        #expect(thirteen?.commonCompanies.count == 8)
        let thirty = LaunchOptions.parse(["--samples", "--companies", "30"]).configuration.settings
        #expect(thirty?.companies.count == 30)
        #expect(thirty?.commonCompanies.count == 8)
        #expect(thirty?.commonCompanies.first?.name == "Marlow Law")
        #expect(thirty?.shownLimit == 12)
    }

    @Test func setupArgumentsChoosePretendBellsAndCompanies() {
        let defaults = LaunchOptions.parse([])
        #expect(!defaults.setupReset)
        #expect(defaults.finderMode == nil)
        #expect(defaults.setupCompanyCount == nil)

        for mode in SetupFinderMode.allCases {
            let options = LaunchOptions.parse(["--finder", mode.rawValue, "--setup-reset"])
            #expect(options.finderMode == mode)
            #expect(options.setupReset)
        }
        #expect(LaunchOptions.parse(["--finder", "wrong-password"]).finderMode == .wrongPassword)
        #expect(LaunchOptions.parse(["--finder", "nope"]).finderMode == nil)
        #expect(LaunchOptions.parse(["--setup-companies", "1"]).setupCompanyCount == 1)
        #expect(LaunchOptions.parse(["--setup-companies", "300"]).setupCompanyCount == 300)
        #expect(LaunchOptions.parse(["--setup-companies", "0"]).setupCompanyCount == nil)
        #expect(LaunchOptions.parse(["--setup-companies", "301"]).setupCompanyCount == nil)
        #expect(LaunchOptions.parse(["--setup-companies", "many"]).setupCompanyCount == nil)
    }

    @Test func buildingNameLaunchArgumentIsNonEmptyUpTo80Characters() {
        let longName = "Harbour House Executive Business Centre Group"
        #expect(LaunchOptions.parse(["--building-name", longName]).buildingName == longName)
        #expect(LaunchOptions.parse(["--building-name", String(repeating: "a", count: 80)]).buildingName?.count == 80)
        #expect(LaunchOptions.parse(["--building-name", String(repeating: "a", count: 81)]).buildingName == nil)
        #expect(LaunchOptions.parse(["--building-name", ""]).buildingName == nil)
        #expect(LaunchOptions.parse(["--building-name"]).buildingName == nil)
        #expect(LaunchOptions.parse([]).buildingName == nil)
    }

    @Test func seededOwnSettingsTakeTheCompanyCountAndBuildingName() {
        let plain = AppRuntime.seededOwnSetup()
        #expect(plain.buildingName == "Harbour House")
        #expect(plain.companies.map(\.name) == ["Marlow Law", "Kauri Accounting", "Harbour Legal", "Bridge Physio"])
        #expect(plain.companies.last?.bellID == nil)
        #expect(plain.companies.dropLast().allSatisfy { $0.bellID != nil })
        #expect(plain.hours.count == 5)

        let one = AppRuntime.seededOwnSetup(companyCount: 1)
        #expect(one.companies.count == 1)
        #expect(one.companies.first?.name == "Marlow Law")
        #expect(one.companies.first?.bellID != nil)

        let seven = AppRuntime.seededOwnSetup(companyCount: 7)
        #expect(seven.companies.count == 7)
        #expect(seven.companies.last?.name == "Alder & Co")
        #expect(seven.companies.last?.bellID == nil)
        #expect(seven.companies.dropLast().allSatisfy { $0.bellID != nil })

        let longName = "Harbour House Executive Business Centre Group"
        #expect(longName.filter(\.isLetter).count == 40)
        #expect(longName.count == 45)
        let thirty = AppRuntime.seededOwnSetup(companyCount: 30, buildingName: longName)
        #expect(thirty.companies.count == 30)
        #expect(thirty.companies.last?.name == "Silver Birch Spa")
        #expect(thirty.companies.last?.bellID == nil)
        #expect(thirty.companies.dropLast().allSatisfy { $0.bellID != nil })
        #expect(thirty.buildingName == longName)
    }

    @Test func setupArgumentsWithoutSamplesStillLeaveTheSampleConfigurationAlone() {
        let configuration = LaunchOptions.parse([
            "--setup-reset", "--finder", "three", "--setup-companies", "300",
        ]).configuration
        #expect(configuration.settings == nil)
        #expect(configuration.bell == nil)
    }

    @Test func withoutSamplesThereIsOnlyTheStartScreen() {
        let configuration = LaunchOptions.parse([]).configuration
        #expect(configuration.settings == nil)
        #expect(configuration.bell == nil)
        #expect(configuration.system == nil)
    }

    @Test func samplesConfigurationUsesHarbourHouseAndThePretendBell() {
        let configuration = LaunchOptions.parse(["--samples", "--time", "2026-01-04T20:41:00Z"]).configuration
        #expect(configuration.settings?.buildingName == "Harbour House")
        #expect(configuration.settings?.companies.count == 6)
        #expect(configuration.bell != nil)
        #expect(configuration.system == nil)
        #expect(configuration.waitSeconds == Samples.settings.waitSeconds)
        #expect(configuration.time.now() >= date("2026-01-04T20:41:00Z"))
    }

    @Test func shortWaitScalesTheClockAndTheWait() {
        let configuration = LaunchOptions.parse(["--samples", "--wait", "2", "--time", "2026-01-04T20:41:00Z"]).configuration
        #expect(configuration.waitSeconds == 10)
        #expect(configuration.settings?.waitSeconds == 45)
        #expect(configuration.time.now() >= date("2026-01-04T20:41:00Z"))
    }

    @Test @MainActor func setupOnlyModelHasNoSession() {
        let model = AppModel(configuration: .setupOnly)
        #expect(model.session == nil)
        #expect(model.settings == nil)
        #expect(!model.isOpen)
    }

    @Test @MainActor func bellHoursLineUsesTheDoorZone() {
        let open = LaunchOptions.parse(["--samples", "--time", "2026-01-04T20:41:00Z"]).configuration
        let openModel = AppModel(configuration: open)
        #expect(openModel.bellHoursLine == "Bells ring 8:00am to 5:00pm, Monday to Friday")
    }

    @Test @MainActor func samplesModelIsOpenOnMondayMorningAndClosedOnSundayEvening() {
        let open = LaunchOptions.parse(["--samples", "--time", "2026-01-04T20:41:00Z"]).configuration
        let openModel = AppModel(configuration: open)
        #expect(openModel.session != nil)
        #expect(openModel.isOpen)
        #expect(openModel.settings?.buildingName == "Harbour House")

        let closed = LaunchOptions.parse(["--samples", "--time", "2026-01-04T06:00:00Z"]).configuration
        let closedModel = AppModel(configuration: closed)
        #expect(closedModel.session != nil)
        #expect(!closedModel.isOpen)
        #expect(closedModel.doorHours?.nextOpen == date("2026-01-04T19:00:00Z"))
    }
}
