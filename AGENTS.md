# Rules for anyone (or anything) writing code here

This repository will become public, with its full history. Write every commit as if it already is.

1. **No private data, ever.** No real companies, people, addresses, emails, network details, keys or internal notes. Samples use "Harbour House" with Marlow Law, Kauri Accounting, Harbour Legal, Bridge Physio, Mason & Lee and Northlight Studio.
2. **Nothing tied to one connected system.** LiteHQ is one system that can connect. App code never names it. Anything a system needs goes through `guide/`.
3. **The guide comes first.** Change `guide/openapi.yaml` before changing a message, and keep `pretend-system` in step with it.
4. **Ringing never waits for the internet.** The local bell and the message to a connected system are separate; one failing never stops the other.
5. **Keep it small.** No new library without a written reason in the pull request. Swift code uses Apple's frameworks only. `pretend-system` uses Node with no packages.
6. **The app never unlocks a door.** Refuse any change that adds it.
7. **Say what was really tested.** A bell is listed as tested only after a person heard it ring.
8. **Plain look.** The device's own font, neutral greys, one color the owner picks. No fonts, logos or pictures we do not own the right to give away.

## Checks

```sh
swift test --package-path ipad/FrontBellCore   # Swift Testing, works without Xcode
node --test pretend-system/*.test.mjs                    # Node 22 or later
ipad/bin/build                                 # needs Xcode and XcodeGen
```

Use Swift Testing (`import Testing`), not XCTest, in `FrontBellCore`.
