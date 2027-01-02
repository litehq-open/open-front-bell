import Foundation
import Testing
@testable import OpenFrontBell

struct SettingsPageStatusTests {
    private func status(
        companies: Int = 4,
        withoutBell: Int = 0,
        openDays: Int = 5,
        pinSet: Bool = true,
        networkDenied: Bool? = false,
        connected: Bool = false,
        building: String = "Harbour House"
    ) -> SettingsPageStatus {
        SettingsPageStatus(
            companyCount: companies,
            companiesWithoutBell: withoutBell,
            openDays: openDays,
            pinSet: pinSet,
            networkDenied: networkDenied,
            connected: connected,
            buildingName: building
        )
    }

    @Test func pagesAppearInTheOrderTheMenuAndPageButtonUse() {
        let pages = SettingsPageID.allCases
        #expect(pages.map(\.name) == [
            "Overview", "Companies", "Bells", "Opening hours", "Building", "PIN", "Connection",
        ])
        #expect(pages.map(\.number) == [1, 2, 3, 4, 5, 6, 7])
        #expect(pages.first?.previous == nil)
        #expect(pages.first?.next == .companies)
        #expect(pages.last?.next == nil)
        #expect(pages.last?.previous == .pin)
        #expect(SettingsPageID.building.previous == .openingHours)
        #expect(SettingsPageID.building.next == .pin)
    }

    @Test func overviewSaysEverythingWorksWhenNothingNeedsALook() {
        let allGood = status()
        #expect(allGood.attentionCount == 0)
        #expect(allGood.overviewState == "Everything works")
        #expect(!allGood.needsAttention(.overview))
        #expect(!allGood.needsAttention(.bells))
        #expect(!allGood.needsAttention(.openingHours))
        #expect(!allGood.needsAttention(.pin))
        #expect(allGood.bellsState == "4 bells")
        #expect(allGood.openingHoursState == "5 days a week")
        #expect(allGood.pinState == "Set")
        #expect(allGood.connectionState == "Works on its own")
    }

    @Test func overviewCountsEachThingThatNeedsALookInWords() {
        let one = status(withoutBell: 1)
        #expect(one.attentionCount == 1)
        #expect(one.overviewState == "Look at 1 thing")
        #expect(one.bellsState == "1 without a bell")
        #expect(one.needsAttention(.overview))
        #expect(one.needsAttention(.bells))

        let two = status(withoutBell: 2, openDays: 0)
        #expect(two.attentionCount == 2)
        #expect(two.overviewState == "Look at 2 things")
        #expect(two.openingHoursState == "No open days")
        #expect(two.needsAttention(.openingHours))

        let three = status(withoutBell: 2, openDays: 0, networkDenied: true)
        #expect(three.attentionCount == 3)
        #expect(three.overviewState == "Look at 3 things")

        let four = status(withoutBell: 2, openDays: 0, pinSet: false, networkDenied: true)
        #expect(four.attentionCount == 4)
        #expect(four.overviewState == "Look at 4 things")
        #expect(four.pinState == "Not set")
        #expect(four.needsAttention(.pin))
    }

    @Test func aNetworkCheckThatHasNotAnsweredYetIsNotCountedAsTrouble() {
        let checking = status(withoutBell: 0, networkDenied: nil)
        #expect(!checking.networkNeedsAttention)
        #expect(checking.attentionCount == 0)
        #expect(checking.overviewState == "Everything works")

        let denied = status(withoutBell: 0, networkDenied: true)
        #expect(denied.networkNeedsAttention)
        #expect(denied.attentionCount == 1)
        #expect(denied.overviewState == "Look at 1 thing")
    }

    @Test func stateLinesUseSingularAndPluralWords() {
        #expect(status(companies: 1, withoutBell: 0).companiesState == "1 company")
        #expect(status(companies: 0, withoutBell: 0).companiesState == "0 companies")
        #expect(status(companies: 4, withoutBell: 0).companiesState == "4 companies")

        #expect(status(companies: 1, withoutBell: 0).bellsState == "1 bell")
        #expect(status(companies: 3, withoutBell: 0).bellsState == "3 bells")
        #expect(status(companies: 3, withoutBell: 1).bellsState == "1 without a bell")
        #expect(status(companies: 3, withoutBell: 2).bellsState == "2 without a bell")

        #expect(status(openDays: 1).openingHoursState == "1 day a week")
        #expect(status(openDays: 5).openingHoursState == "5 days a week")
        #expect(status(openDays: 0).openingHoursState == "No open days")
    }

    @Test func everyPageHasItsOwnStateLineAndBuildingShowsItsName() {
        let sample = status(companies: 4, withoutBell: 1, openDays: 5, pinSet: true, networkDenied: false, connected: true, building: "Harbour House")
        #expect(sample.state(for: .overview) == "Look at 1 thing")
        #expect(sample.state(for: .companies) == "4 companies")
        #expect(sample.state(for: .bells) == "1 without a bell")
        #expect(sample.state(for: .openingHours) == "5 days a week")
        #expect(sample.state(for: .building) == "Harbour House")
        #expect(sample.state(for: .pin) == "Set")
        #expect(sample.state(for: .connection) == "Connected")
        #expect(sample.connectionState == "Connected")
        #expect(!sample.needsAttention(.companies))
        #expect(!sample.needsAttention(.building))
        #expect(!sample.needsAttention(.connection))
    }

    @Test @MainActor func theLocalNetworkCheckRunsOnlyOnce() async {
        var calls = 0
        let model = SettingsPagesModel(networkCheck: {
            calls += 1
            return true
        })
        #expect(model.networkDenied == nil)
        await model.checkNetwork()
        #expect(calls == 1)
        #expect(model.networkDenied == true)
        await model.checkNetwork()
        #expect(calls == 1)
        #expect(model.networkDenied == true)
    }

    @Test @MainActor func saveBeforeClosingRunsEachPagesOwnSaveHook() async {
        var saved: [String] = []
        let model = SettingsPagesModel(networkCheck: { false })
        model.setSaveHook(for: .companies) { saved.append("companies") }
        model.setSaveHook(for: .building) { saved.append("building") }
        await model.saveBeforeClosing()
        #expect(saved == ["companies", "building"])
    }

    @Test @MainActor func anIdleCloseIsSavedASecondBeforeTheGateLocks() {
        var now = Date(timeIntervalSince1970: 1_000)
        let model = SettingsPagesModel(networkCheck: { false }, now: { now })
        #expect(!model.isAboutToBeIdle(), "no idle before the gate opens")
        model.markOpened()
        #expect(!model.isAboutToBeIdle())
        now = now.addingTimeInterval(SettingsPagesModel.openIdleSeconds - 2)
        #expect(!model.isAboutToBeIdle())
        now = now.addingTimeInterval(SettingsPagesModel.idleSaveMargin)
        #expect(model.isAboutToBeIdle())
    }
}
