import Foundation
import FrontBellCore
import Testing
@testable import OpenFrontBell

struct CompaniesPageLogicTests {
    @Test func wordsAreTrimmedLikeTheSavedCompany() {
        let words = CompaniesPageLogic.words(name: "  Marlow Law ", whereToFind: " Level 1 ", phone: " 555 0100 ")
        #expect(words == CompaniesPageLogic.Words(name: "Marlow Law", whereToFind: "Level 1", phone: "555 0100"))
    }

    @Test func aNewCompanyOnlyHasChangesWhenSomethingWasTyped() {
        let empty = CompaniesPageLogic.words(name: "", whereToFind: "   ", phone: "")
        #expect(!CompaniesPageLogic.hasChanges(words: empty, comparedTo: nil))

        let named = CompaniesPageLogic.words(name: "Mason & Lee", whereToFind: "", phone: "")
        #expect(CompaniesPageLogic.hasChanges(words: named, comparedTo: nil))

        let onlyPlace = CompaniesPageLogic.words(name: "", whereToFind: "Level 3, Suite 7", phone: "")
        #expect(CompaniesPageLogic.hasChanges(words: onlyPlace, comparedTo: nil))
    }

    @Test func aSavedCompanyHasChangesOnlyWhenItsWordsDiffer() {
        let saved = Company(id: "marlow-law", name: "Marlow Law", whereToFind: "Level 1, Suite 2", phone: nil)
        let same = CompaniesPageLogic.words(name: "Marlow Law", whereToFind: "Level 1, Suite 2", phone: "")
        #expect(!CompaniesPageLogic.hasChanges(words: same, comparedTo: saved))

        let renamed = CompaniesPageLogic.words(name: "Marlow Law West", whereToFind: "Level 1, Suite 2", phone: "")
        #expect(CompaniesPageLogic.hasChanges(words: renamed, comparedTo: saved))

        let moved = CompaniesPageLogic.words(name: "Marlow Law", whereToFind: "Level 1, Suite 3", phone: "")
        #expect(CompaniesPageLogic.hasChanges(words: moved, comparedTo: saved))

        let phoned = CompaniesPageLogic.words(name: "Marlow Law", whereToFind: "Level 1, Suite 2", phone: "555 0100")
        #expect(CompaniesPageLogic.hasChanges(words: phoned, comparedTo: saved))
    }

    @Test func aSavedPhoneCountsAsSaved() {
        let saved = Company(id: "bridge-physio", name: "Bridge Physio", whereToFind: nil, phone: "555 0100")
        let same = CompaniesPageLogic.words(name: "Bridge Physio", whereToFind: "", phone: "555 0100")
        #expect(!CompaniesPageLogic.hasChanges(words: same, comparedTo: saved))

        let cleared = CompaniesPageLogic.words(name: "Bridge Physio", whereToFind: "", phone: "")
        #expect(CompaniesPageLogic.hasChanges(words: cleared, comparedTo: saved))
    }
}

struct BellsPageLogicTests {
    @Test @MainActor func aCompanyWithoutABellIsKnown() {
        #expect(BellsPageLogic.hasNoBell(Company(id: "bridge-physio", name: "Bridge Physio", bellID: nil)))
        #expect(BellsPageLogic.hasNoBell(Company(id: "bridge-physio", name: "Bridge Physio", bellID: "  ")))
        #expect(!BellsPageLogic.hasNoBell(Company(id: "marlow-law", name: "Marlow Law", bellID: "bell-marlow-law")))
    }

    @Test @MainActor func theBellFieldNamesTheBellOrSaysWhatIsKnown() {
        let found = [SetupBell(id: "bell-a", name: "Bell A")]
        #expect(
            BellsPageLogic.bellLabel(company: Company(id: "a", name: "A", bellID: "bell-a"), foundBells: found)
                == "Bell A"
        )
        #expect(
            BellsPageLogic.bellLabel(company: Company(id: "b", name: "B", bellID: "bell-old"), foundBells: found)
                == SetupFlow.savedBellText
        )
        #expect(
            BellsPageLogic.bellLabel(company: Company(id: "c", name: "C", bellID: nil), foundBells: found)
                == SetupFlow.noBellText
        )
        #expect(
            BellsPageLogic.bellLabel(company: Company(id: "d", name: "D", bellID: "bell-a"), foundBells: [])
                == SetupFlow.savedBellText
        )
    }

    @Test @MainActor func bellChoicesStartWithNoBellAndGreyABellAnotherCompanyUses() {
        let choices = BellsPageLogic.choices(noBellTitle: SetupFlow.noBellText, bells: [
            SetupBellChoice(id: "bell-a", name: "Bell A", usedByCompanyName: "Bridge Physio", isAvailable: false),
            SetupBellChoice(id: "bell-b", name: "Bell B", usedByCompanyName: nil, isAvailable: true),
        ])
        #expect(choices.map(\.id) == ["", "bell-a", "bell-b"])
        #expect(choices[0].title == "No bell yet")
        #expect(choices[0].isEnabled)
        #expect(choices[1].title == "Bell A")
        #expect(!choices[1].isEnabled)
        #expect(choices[1].secondLine == "Used by Bridge Physio")
        #expect(choices[2].title == "Bell B")
        #expect(choices[2].isEnabled)
        #expect(choices[2].secondLine == nil)
    }

    @Test @MainActor func aBellThatCannotBeTakenWithoutACompanyStillSaysWhy() {
        let choices = BellsPageLogic.choices(noBellTitle: SetupFlow.noBellText, bells: [
            SetupBellChoice(id: "bell-a", name: "Bell A", usedByCompanyName: nil, isAvailable: false),
        ])
        #expect(!choices[1].isEnabled)
        #expect(choices[1].secondLine == "Used by another company")
    }

    @Test @MainActor func ringChoicesAreTheThreeLengthsInSeconds() {
        let choices = BellsPageLogic.ringChoices()
        #expect(choices.map(\.id) == ["3", "5", "10"])
        #expect(choices.map(\.title) == ["3 seconds", "5 seconds", "10 seconds"])
        #expect(choices.allSatisfy { $0.isEnabled })
        #expect(choices.allSatisfy { $0.secondLine == nil })
    }
}
