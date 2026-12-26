# How a bell works

A bell here is **one ready-made device per office that plugs into the wall, has its own sound and joins the Wi-Fi**. No wiring. The iPad tells it to ring over the building's own network.

## First bell to try: TP-Link Tapo H100

- A plug-in hub with a built-in speaker, 19 ringtones, three volume levels and a siren of up to 90 dB, by its maker's description.
- TP-Link does not publish a guide for ringing it from another app. Its own app has a **Third-Party Compatibility** switch, and other open source projects ring it over the local network that way.
- It needs a TP-Link account for set-up. Use one made only for the bells. The app keeps only a hash of that account in the iPad's keychain and never sends it to a connected system.

### What has been proved on a real H100

Tested on two H100 bells, model H100(AU), hardware 1.0, firmware 1.7.10, on 26 December 2026:

- With **Third-Party Compatibility** turned on in the TP-Link app, the bell offers the KLAP login (version 2) over plain HTTP on port 80. With the switch off it offers only TPAP and cannot be rung by our code. The switch must stay on.
- One bell at a time rings, and then stops, when told to stop.
- Both bells ring, each on its own, and both stop.
- `play_alarm` was accepted in about 20 to 45 ms. Asking the bell for its details straight afterwards showed it ringing, and only that bell.
- The bell lists 19 sounds.

These were checked by sending the commands from a computer on the same Wi-Fi and reading the bell's reply. Still open:

- Whether it rings with the internet unplugged.
- Whether it rings after the bell has been switched off and on (a power cut).
- Whether the bell keeps working after a firmware update. Automatic firmware updates should be turned off in the TP-Link app, because an update can lock the bell again.

The app keeps only a 32-byte hash made from the bell account's email and password, in the iPad's keychain. That hash is all the KLAP login needs. The email and password themselves are never stored, logged, put in an error, or sent to a connected system. The bell's own id and last address are kept in the keychain too, so the app can find it again.

## Rules for every bell

1. The app talks to bells only through `BellRinging`, so a different bell can be added without changing the screens.
2. It must ring without the internet.
3. Addresses change. Store the bell's own id and look up the address again when a call fails.
4. Ring twice only when the first call was never sent.
5. "Rang" means the bell replied with success. It can't prove that anyone heard it.
6. Never wire or link a bell to a door lock.

Sources: [Tapo H100](https://www.tp-link.com/au/home-networking/smart-hub/tapo-h100/), [the compatibility switch](https://www.home-assistant.io/integrations/tplink/)
