# Open Front Bell for iPad

The app around `FrontBellCore`. On first launch it shows the set-up screens:
name and look, the bell account and companies, opening hours and a PIN. A
finished set-up opens the visitor screens and rings the saved bells. Debug
builds can also run the sample companies with a pretend bell through
`--samples`.

Settings opens by holding the logo and entering the PIN. It has seven pages in
order: Overview, Companies, Bells, Opening hours, Building, PIN and Connection.
On its side a side menu lists the pages with a short state line each, and
Hide menu / Show menu remembers its choice. Upright, a page button between two
arrows shows the current page and opens the same list; the same button shows on
its side when the menu is hidden. Each page ends with Before and Next when
there is no side menu.

## Build and test

```sh
ipad/bin/build
```

On GitHub the tests that only take pictures are left out (`IPAD_SCREENSHOTS=0`). Run the command above on your own Mac to get them.

This needs Xcode with an iPad simulator and [XcodeGen](https://github.com/yonaskolb/XcodeGen).
It runs `xcodegen generate`, then `xcodebuild test` on the simulator named
"iPad (A16)" (set `IPAD_SIMULATOR` to use another one), with signing off and
derived data in `ipad/DerivedData`. The script stops at the first error.

Screenshots from the interface tests are written to `ipad/shots/` (ignored by git):
`first`, `ringing`, `coming`, `no-answer`, `bell-problem`, `closed`, `setup-start`,
`one`, `four`, `eight`, `twelve`, `thirty`, `find` and `find-nothing` upright and
sideways, plus `first-accessibility-upright` and `thirty-accessibility-upright`.
The set-up screens add `setup-name-look`, `setup-bells-found`, `setup-bells-locked`,
`setup-bells-none`, `setup-companies`, `setup-hours`, `setup-pin`, `setup-ready`,
`setup-time-picker` and `setup-closed-date-picker`, upright and sideways.
The details screens add `ringing-details`, `details-keyboard`, `details-sent`,
`details-waiting`, `details-could-not-save`, `no-answer-details`,
`details-after-hours` and `ringing-no-details`, upright and sideways.
The Settings pages add `settings-overview`, `settings-companies`,
`settings-bells`, `settings-opening-hours`, `settings-building`, `settings-pin`
and `settings-connection`, upright and sideways, the open page list as
`settings-menu-upright` and `settings-menu-sideways`, and one open dropdown as
`settings-dropdown-upright` and `settings-dropdown-sideways`. With 30 companies
and the 40-letter building name, `settings-overview`, `settings-companies`,
`settings-bells`, `settings-building` and `settings-menu` upright and sideways
add the suffix `-30` (for example `settings-building-sideways-30`).

### The build number

The build number is the number of commits up to the one being built.
`ipad/bin/build --build-number` prints it, and needs no Xcode. The script gives it
to Xcode as `CURRENT_PROJECT_VERSION`; do the same when you build for a real iPad
in another way:

```sh
xcodebuild ... CURRENT_PROJECT_VERSION="$(ipad/bin/build --build-number)"
```

Without git, or in a clone without the whole history, the number is 1.
Started straight from Xcode it is also 1.

## The self-check file

At every start, and then every 5 minutes, the app writes
`Application Support/FrontBell/self-check.json`: the time, version and build, how
many companies there are and how many have no bell, whether a PIN and a bell
account are saved, whether visitor details are waiting, the last contact with a
connected system, and for each bell its id, whether it is the iPad's own or
from the connected system, whether it answered and in how many milliseconds.
It never holds a password, key, PIN, email, name or anything a
visitor typed, and the check never rings a bell.

## Trying the samples

A debug build started with `--samples` uses Harbour House and its six companies,
and a pretend bell. Without `--samples` the app runs the set-up screens and then
the visitor screens for the saved set-up.

| Launch argument | What it does |
|---|---|
| `--no-animations` | Disable UIKit and SwiftUI animations (debug builds only). |
| `--samples` | Use the sample building, companies and pretend bell (debug builds only). |
| `--companies <1-30>` | Use this many sample companies (debug builds only, needs `--samples`). |
| `--bell rang\|failed\|none` | What the pretend bell answers (default `rang`). |
| `--answer coming\|cannot-come\|waiting` | Add a pretend connected system with this answer. |
| `--wait <seconds>` | Make the ring wait take this many real seconds (for tests). |
| `--bell-delay <0-2>` | Seconds the pretend bell takes to answer (debug builds only, needs `--samples`). |
| `--hold-clock` | Stop the door clock, so no screen changes by itself; the interface tests move it (debug builds only). |
| `--time <ISO8601>` | Start the door clock at a fixed time, e.g. `2026-01-04T20:41:00Z`. |
| `--setup-reset` | Forget the saved set-up and start at the first set-up screen (debug builds only). |
| `--finder three\|none\|locked\|wrong-password\|denied` | What the pretend bell finder answers (debug builds only). `three` finds Bell A, Bell B and Bell C; `denied` pretends local network access was refused. |
| `--setup-companies <1-300>` | Save a ready set-up with this many sample companies, so the app opens at the opening hours step or later (debug builds only). With `--seed-own-settings` it chooses the seeded door's company count instead, from the 30 made-up sample companies: the last company has no bell when the count is 2 or more, and one company keeps its bell. |
| `--seed-own-settings` | Start with a saved door on its own: four companies (one without a bell), a PIN (395827) and Monday to Friday hours, so Settings tests reach a known front door quickly (debug builds only). |
| `--building-name <text>` | Use this building name for the seeded door instead of Harbour House; 1 to 80 characters, ignored when empty or longer (debug builds only, needs `--seed-own-settings`). |
| `--details` | Connect the samples, turn details on and use a pretend details sender that answers ok (debug builds only). |
| `--details-sender ok\|slow\|down` | Choose how the pretend details sender answers, also turning details on (debug builds only). `slow` waits two seconds; `down` leaves details waiting. |
| `--details-queue full` | Fill the details queue with 200 sample entries first, also turning details on (debug builds only), so the next Send says it could not save. |

Samples and pretend finder results exist only in debug builds. A release build
has no way to reach them: it starts at the saved set-up step, or on the visitor
screens when the set-up is finished.

## Layout

- `ipad/project.yml` — the XcodeGen project, bundle id `org.example.openfrontbell`.
- `ipad/App/` — the SwiftUI app. `Look.swift` holds every colour, size and corner,
  including the rule that picks white or black text on the owner colour.
- `ipad/AppUITests/` — Swift Testing unit tests and XCTest interface tests.
- `ipad/FrontBellCore/` — the shared core package, including the debug-only samples.
