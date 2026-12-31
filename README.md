# Open Front Bell

A free iPad app for a locked front door. Visitors tap the company they came to see, a bell rings in that office, and someone comes to open the door. On its own, the app asks visitors for nothing. When connected, the form asks for what the system's settings ask for, including a message while the bell rings.

**Status: early work. Nothing here is ready at a real door. The app rings a TP-Link Tapo H100, but it has not yet been heard ringing a real bell from the iPad app. On 26 December 2026, commands from a computer on the same Wi-Fi were accepted by two real H100 bells.**

## What it does

- Shows a list of companies on an iPad beside the door.
- Rings a Wi-Fi bell over your local network. Ringing with the internet unplugged has not been checked yet.
- Works on its own with no account. Connecting to your own software is described in `guide/` and is available from the start screen or Settings when the iPad is used on its own.

## What's inside

| Folder | What it is |
|---|---|
| `ipad` | The iPad app, and `ipad/FrontBellCore`, the part with no screens |
| `guide` | The connection guide: every message the app and a connected system may exchange |
| `pretend-system` | A small stand-in for a connected system, so anyone can test |
| `docs` | Design notes, tested bells and set-up |

## Bells

| Bell | Result |
|---|---|
| TP-Link Tapo H100, a plug-in chime | Commands from a computer on the same Wi-Fi were accepted by two real H100 bells on 26 December 2026. See [what was tried](docs/bells.md). |

Checks with the internet unplugged and after a power cut are still open.

The app does not unlock doors. A bell must never be wired to a lock.

## Privacy

On its own, the app asks visitors for nothing. When connected, the form asks for what the system's settings ask for, including a message while the bell rings. Anything a visitor types is deleted from the iPad once the connected system confirms it.

## Help

Open an issue to report a problem or suggest a small fix. For a security problem, read [SECURITY.md](SECURITY.md) first. There is no promise of support.

## Licence

Apache 2.0. Copyright 2026 NZWE, Inc. The licence covers the code, not the names or logos of any company that uses it.
