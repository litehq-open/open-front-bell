# Design roles

This file records the look implemented in the app code on `main`. Screen changes use these roles. `docs/design.md` is the older screen and words document, kept as history.

Every value below names its source file. Point values are SwiftUI points. The shared values are in `ipad/App/Look.swift` unless another file is named.

## Colour

| Role | Value | Source |
|---|---|---|
| Screen background | `#F4F5F6` | `ipad/App/Look.swift`, `Look.backgroundRGB` |
| Card fill | `#FFFFFF` | `Look.cardRGB` |
| Card border | `#D9DBDF` | `Look.cardBorderRGB` |
| Main text | `#17181C` | `Look.textRGB` |
| Secondary text | `#4A4B55` | `Look.secondTextRGB` |
| Default owner colour | `#0F6B4C` | `Look.defaultOwnerHex`; also `OwnSetup.defaultColor` in `ipad/FrontBellCore/Sources/FrontBellCore/Settings/OwnSetup.swift` |
| Closed screen | `#0A0B10` | `Look.closedRGB` |
| Pressed card | `#E6E8EB` | `Look.pressedCardRGB` |
| Disabled card | `#ECEEF1` | `Look.disabledCardRGB` |
| Search and unfocused field border | `#9A9DA6` | `Look.searchBorderRGB` |
| White and black contrast candidates | `#FFFFFF` and `#000000` | `Look.whiteRGB`, `Look.blackRGB` |

The owner picks the owner colour in set-up with the `ColorPicker` and `flow.setColor` (`ipad/App/SetupNameLookView.swift`, `colorBinding`), and can change it later in Settings with the system `ColorPicker`, with opacity disabled, and `flow.edit` (`ipad/App/SettingsScreen.swift`, lines 78-83). The saved value is `OwnSetup.color`, which defaults to `#0F6B4C` (`ipad/FrontBellCore/Sources/FrontBellCore/Settings/OwnSetup.swift`, `OwnSetup.defaultColor`); `Look.ownerRGB` and `Theme(hex:)` read it for the app (`ipad/App/Look.swift`).

Text and symbols need at least 4.5:1 contrast with their background. On an owner-colour fill, `Theme` chooses whichever of white and black has greater contrast, with white winning a tie. On white, the owner colour is used if it reaches 4.5:1; otherwise main text is used. `Look` and `Theme` in `ipad/App/Look.swift` define these rules. The closed visitor header uses white text on the closed-screen colour (`ipad/App/VisitorScaffold.swift`).

## Type

All `lookFont` roles use the system font and scale with the iPad text size through `ScaledMetric`, relative to the listed text style. Roles and base sizes are in `ipad/App/Look.swift`.

| Role | Base size and weight | Scales relative to |
|---|---|---|
| Title | 44 pt, bold | `.largeTitle` |
| State title | 48 pt, bold | `.largeTitle` |
| Company name | 26 pt, bold | `.title2` |
| Header name | 20 pt, bold | `.headline` |
| List name | 20 pt, bold | `.headline` |
| State body | 24 pt, regular | `.title3` |
| Body | 20 pt, regular | `.body` |
| Small | 16 pt, regular | `.callout` |
| Small bold | 16 pt, semibold | `.callout` |
| Button | 20 pt, semibold | `.body` |
| Card action | 16 pt, semibold | `.callout` |

The company name role can also receive a layout-selected size (`Look.companyName(size:)`). The grid layout chooses that size by company count and available space, so 26 pt is its default role value, not a fixed size in every grid card (`ipad/App/FirstView.swift`, `CompanyCard`; `ipad/FrontBellCore/Sources/FrontBellCore/Directory/DirectoryLayout.swift`).

## Shape and targets

| Role | Value | Source |
|---|---:|---|
| Corner radius | 4 pt | `Look.corner` |
| Standard border | 1 pt | `Look.borderWidth` |
| Pressed or focused border | 2 pt | `Look.pressedBorderWidth` |
| Visitor target minimum height | 64 pt | `Look.targetHeight` |
| Set-up target minimum height | 44 pt | `Look.setupTargetHeight` |

## Spacing and padding

These are named values in `ipad/App/Look.swift`; each role has one shared value.

| Role | Value |
|---|---:|
| Screen padding | 32 pt |
| Block padding | 40 pt |
| Panel padding | 32 pt |
| Card-area padding | 36 pt |
| Header padding | 20 pt |
| Card content padding | 20 pt |
| Grid spacing | 16 pt |
| List spacing | 8 pt |
| Field-group spacing | 16 pt |
| Section spacing | 24 pt |
| Title-to-body spacing | 12 pt |
| Card content spacing | 8 pt |
| Button spacing | 16 pt |
| Button horizontal padding | 28 pt |
| Visitor button vertical padding | 12 pt |
| Set-up button vertical padding | 8 pt |
| Set-up field vertical padding | 12 pt |
| Set-up list-row vertical padding | 10 pt |
| Badge horizontal padding | 16 pt |
| Badge vertical padding | 6 pt |
| Header spacing | 16 pt |
| Notice vertical padding | 12 pt |
| Details field spacing | 8 pt |
| Details compact spacing | 8 pt |
| Details compact padding | 16 pt |
| Details owner padding | 24 pt |
| Details field vertical padding | 12 pt |

Named layout limits are 560 pt maximum width and 520 pt minimum height for the setup start card, 320 pt maximum width for the setup notice/back area, 720 pt maximum width for state content, and 1120 pt maximum content width (`Look.setupStartMaxWidth`, `setupStartMinHeight`, `setupNoticeBackMaxWidth`, `stateMaxWidth`, `contentMaxWidth`). These are in `ipad/App/Look.swift` lines 141-143 and 192-193. The setup page itself uses `stateMaxWidth` (`ipad/App/SetupComponents.swift`, lines 48-50).

## Visitor layout

The shared visitor header and logo are in `ipad/App/VisitorScaffold.swift`; the card and directory layout are in `ipad/App/FirstView.swift` and `ipad/FrontBellCore/Sources/FrontBellCore/Directory/DirectoryLayout.swift`.

| Role | Value |
|---|---:|
| Logo square | 40 by 40 pt (`Look.logoSize`) |
| Sideways owner panel width | 372 pt (`Look.panelWidth`) |
| State symbol outer circle | 250 pt (`Look.outerCircleSize`) |
| State symbol inner circle | 164 pt (`Look.innerCircleSize`) |
| Completion check circle | 88 pt (`Look.checkCircleSize`) |
| State symbol glyph | 76 pt (`Look.symbolSize`) |
| Company card maximum, more than two companies | 220 pt (`Look.cardMaxHeight`) |
| Company card maximum, one or two companies | 260 pt (`Look.largeCardMaxHeight`) |
| Search field minimum height | 64 pt (`Look.searchHeight`) |

Grid card height also depends on available space and row count, with a 64 pt minimum, then is capped by the company-count maximum (`FirstView.gridRowHeight`, `ipad/App/FirstView.swift`). Upright header title top spacing is 28 pt; sideways layout uses section spacers. The top row has 12 pt spacing and an 8 pt minimum spacer. These values are local to `VisitorHeader` in `ipad/App/VisitorScaffold.swift` lines 66-99 and 103-120. They do not have shared Look roles.

The logo fallback initial uses 20 pt bold text (`VisitorScaffold.swift` lines 28-35). Other icon sizes are also local: search magnifier 20 pt, bell icons 16 pt, and Ring action spacing 6 pt (`FirstView.swift` lines 374-379 and 470-478; `FirstView.swift` lines 517-524). No single shared visitor icon size is used for those icons.

## Details layout

Details roles are named in `Look` in `ipad/App/Look.swift`. `DetailsStateScreen` and `DetailsFormPanel` apply them in `ipad/App/DetailsView.swift`.

| Role | Value |
|---|---:|
| Full state symbol outer circle | 140 pt |
| Full state symbol inner circle | 92 pt |
| Full state symbol glyph | 44 pt |
| Compact state symbol outer circle | 72 pt |
| Compact state symbol inner circle | 48 pt |
| Compact state symbol glyph | 24 pt |
| Form maximum width | 720 pt |
| Message field minimum height | 120 pt |
| Keyboard height change treated as compact | 120 pt |
| Disabled send opacity | 0.45 |

The details owner panel is 372 pt wide in landscape, sharing `Look.panelWidth`. In portrait it fills available width. Full and compact owner padding, spacing, and the form panel's 36 pt padding use the spacing roles above. Compact mode starts when the keyboard reduces the measured height by more than 120 pt (`DetailsView.swift` lines 119-125). A single form field has a 64 pt minimum height; the message field has a 120 pt minimum height (`DetailsView.swift` lines 398-420).

## Components

### Buttons

The visitor primary button uses owner-colour fill, contrast-selected text, 28 pt horizontal and 12 pt vertical padding, and a 64 pt minimum height. Pressing it lowers fill opacity to 0.75. The visitor secondary button uses a white card fill and 1 pt border, with the pressed card fill and 2 pt main-text border. Both use 4 pt corners. See `PrimaryButtonStyle` and `SecondaryButtonStyle` in `ipad/App/Look.swift`.

Set-up primary and secondary buttons use the same fills, text, border and corners, with 8 pt vertical padding and a 44 pt minimum height. Their horizontal padding is 28 pt. `SetupFooter` places them in a horizontal row if it fits, otherwise stacks them (`ipad/App/SetupComponents.swift`, lines 116-137).

On owner-colour state screens, the outline action has owner-contrast text and border; the filled action has a white fill and main text. Those are separate styles from the primary and secondary visitor buttons (`OnOwnerOutlineButtonStyle` and `OnOwnerFilledButtonStyle` in `ipad/App/Look.swift`).

### Field

`SetupLabeledField` uses body text, 20 pt horizontal card padding, 12 pt vertical field padding and a 44 pt minimum height. It has a white fill and 1 pt search-border outline when unfocused; focus changes the border to main text and 2 pt. Source: `ipad/App/SetupComponents.swift`, lines 78-114. Details inputs use their own style with 20 pt horizontal padding, 12 pt vertical padding, a 64 pt single-line minimum or 120 pt message minimum, and the same focus border rule (`ipad/App/DetailsView.swift`, lines 398-420).

### Picker and menu

There is no shared picker or segmented-choice style in the current Settings screen. Its colour control is the system `ColorPicker` with opacity disabled (`ipad/App/SettingsScreen.swift`, lines 78-83). Opening hours use system time and date pickers with different styles: wheel for time and graphical for date (`ipad/App/SetupHoursPINView.swift`, lines 321-377). The "Bell" section has a system segmented `Picker` for ring length, with choices of 3, 5 and 10 seconds. The text above it says "How long the bell rings". This local iPad setting remains editable while connected (`ipad/App/SettingsScreen.swift`, lines 187-203; `ipad/FrontBellCore/Sources/FrontBellCore/Settings/OwnSetup.swift`, lines 28-43). There is no segmented control for look.

The setup time-zone menu label has a white fill, 1 pt search-border outline, 4 pt corners, 28 pt horizontal padding and 8 pt vertical padding (`SetupMenuLabel`, `ipad/App/SetupComponents.swift`, lines 140-167). In Settings, the bell-assignment menu and day-selection menu use native `Menu` controls without a shared custom style (`ipad/App/SettingsScreen.swift`, lines 153-158 and 215-220). The app code contains no `KeyboardNavigationBar` declaration in `SetupComponents.swift`.

### List row and card

A visitor company card has 20 pt padding, 4 pt corners, a white fill and a 1 pt card border. Pressing an enabled card changes its fill to the pressed-card colour and border to 2 pt main text. Its height is at least 64 pt and can be set by the grid layout. Source: `CardButtonStyle`, `ipad/App/Look.swift`, lines 396-431.

A visitor company list row has 20 pt horizontal padding, 12 pt vertical padding, a 64 pt minimum height, 4 pt corners, white fill and a 1 pt card border. Pressing an enabled row uses the same pressed fill and 2 pt main-text border. Source: `ListRowButtonStyle`, `ipad/App/Look.swift`, lines 433-453. This row's 12 pt vertical padding is local, separate from the 10 pt `setupRowVerticalPadding` used by the setup time-zone list (`ipad/App/SetupComponents.swift`, lines 250-280).
