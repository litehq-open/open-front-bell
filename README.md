# Open Front Bell

A free iPad app for a locked front door. Visitors tap the company they came to see, a bell rings in that office, and someone comes to open the door. No typing.

**Status: early work. Nothing here is ready to use at a real door, and no bell has been tested yet.**

## What it does

- Shows a list of companies on an iPad beside the door.
- Rings a Wi-Fi bell inside that company's office, over your own network, even when the internet is down.
- Works on its own with no account, or connects to your own software for phone alerts and "leave your details".

## What's inside

| Folder | What it is |
|---|---|
| `ipad` | The iPad app, and `ipad/FrontBellCore`, the part with no screens |
| `guide` | The connection guide: every message the app and a connected system may exchange |
| `pretend-system` | A small stand-in for a connected system and for a bell, so anyone can test without hardware |
| `docs` | Design notes, tested bells and set-up |

## Bells

| Bell | Result |
|---|---|
| Shelly 1 Gen4 with a 12-volt chime | Planned as the first test |

The app does not unlock doors. A bell must never be wired to a lock.

## Privacy

On its own, the app asks visitors for nothing. When connected, it gets company names and bell settings, never a list of the people who work there. Anything a visitor types is deleted from the iPad once the connected system confirms it.

## Help

Open an issue to report a problem or suggest a small fix. For a security problem, read [SECURITY.md](SECURITY.md) first. There is no promise of support.

## Licence

Apache 2.0. Copyright 2026 NZWE, Inc. The licence covers the code, not the names or logos of any company that uses it.
