# How a bell works

A bell here is **one ready-made device per office that plugs into the wall, has its own sound and joins the Wi-Fi**. No wiring. The iPad tells it to ring over the building's own network.

## First bell to try: TP-Link Tapo H100

- A plug-in hub with a built-in speaker, 19 ringtones, three volume levels and a siren of up to 90 dB, by its maker's description.
- TP-Link does not publish a guide for ringing it from another app. Its own app has a **Third-Party Compatibility** switch, and other open source projects ring it over the local network that way.
- It needs a TP-Link account for set-up. Use one made only for the bells. The app would keep that sign-in in the iPad's keychain and never send it to a connected system.

**Nothing has been tried on a real H100 yet.** Before any app code is written for it, a person must hear one ring from a computer on the same Wi-Fi, with the internet unplugged, and again after the bell is switched off and on.

## Rules for every bell

1. The app talks to bells only through `BellRinging`, so a different bell can be added without changing the screens.
2. It must ring without the internet.
3. Addresses change. Store the bell's own id and look up the address again when a call fails.
4. Ring twice only when the first call was never sent.
5. "Rang" means the bell replied with success. It can't prove that anyone heard it.
6. Never wire or link a bell to a door lock.

Sources: [Tapo H100](https://www.tp-link.com/au/home-networking/smart-hub/tapo-h100/), [the compatibility switch](https://www.home-assistant.io/integrations/tplink/)
