# Open Front Bell for iPad

The visitor app around `FrontBellCore`. It works on its own with sample companies
and a pretend bell: no set-up screens, no real bell and no connection yet.

## Build and test

```sh
ipad/bin/build
```

This needs Xcode with an iPad simulator and [XcodeGen](https://github.com/yonaskolb/XcodeGen).
It runs `xcodegen generate`, then `xcodebuild test` on the simulator named
"iPad (A16)" (set `IPAD_SIMULATOR` to use another one), with signing off and
derived data in `ipad/DerivedData`. The script stops at the first error.

Screenshots from the interface tests are written to `ipad/shots/` (ignored by git):
`first`, `ringing`, `coming`, `no-answer`, `bell-problem`, `closed`, `setup-start`,
`one`, `four`, `eight`, `twelve`, `thirty`, `find` and `find-nothing` upright and
sideways, plus `first-accessibility-upright` and `thirty-accessibility-upright`.
The details screens add `ringing-details`, `details-keyboard`, `details-sent`,
`details-waiting`, `details-could-not-save`, `no-answer-details`,
`details-after-hours` and `ringing-no-details`, upright and sideways.

## Trying the samples

A debug build started with `--samples` uses Harbour House and its six companies,
and a pretend bell. Without `--samples` the app shows the plain start screen.

| Launch argument | What it does |
|---|---|
| `--samples` | Use the sample building, companies and pretend bell (debug builds only). |
| `--companies <1-30>` | Use this many sample companies (debug builds only, needs `--samples`). |
| `--bell rang\|failed\|none` | What the pretend bell answers (default `rang`). |
| `--answer coming\|cannot-come\|waiting` | Add a pretend connected system with this answer. |
| `--wait <seconds>` | Make the ring wait take this many real seconds (for tests). |
| `--time <ISO8601>` | Start the door clock at a fixed time, e.g. `2026-01-04T20:41:00Z`. |
| `--details` | Connect the samples, turn details on and use a pretend details sender that answers ok (debug builds only). |
| `--details-sender ok\|slow\|down` | Choose how the pretend details sender answers, also turning details on (debug builds only). `slow` waits two seconds; `down` leaves details waiting. |
| `--details-queue full` | Fill the details queue with 200 sample entries first, also turning details on (debug builds only), so the next Send says it could not save. |

Samples exist only in debug builds. A release build has no way to reach them and
starts on the plain start screen.

## Layout

- `ipad/project.yml` — the XcodeGen project, bundle id `org.example.openfrontbell`.
- `ipad/App/` — the SwiftUI app. `Look.swift` holds every colour, size and corner,
  including the rule that picks white or black text on the owner colour.
- `ipad/AppUITests/` — Swift Testing unit tests and XCTest interface tests.
- `ipad/FrontBellCore/` — the shared core package, including the debug-only samples.
