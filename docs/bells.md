# How a bell works

The first bell we support is a **Shelly 1 Gen4** Wi-Fi switch. It closes a dry contact for a moment, which powers a separate low-voltage chime. Facts below come from Shelly's own documentation, linked at the end. Nothing here has been tried on a real switch yet.

- **Finding one:** browse Bonjour for `_shelly._tcp` on the same network. Do not reject a device because of its `gen` text record: the documentation lists only 2 and 3.
- **Checking what it is:** `GET http://ADDRESS/shelly` works without a password. Keep `id`, `mac`, `model`, `gen` and `auth_en`. Do not hard-code a `model` value.
- **Ringing:** `GET http://ADDRESS/rpc/Switch.Set?id=0&on=true&toggle_after=1`. The reply is JSON with `was_on`. The documentation does not show `toggle_after` in this exact GET form, so prove it on a real switch. The JSON-RPC form, a `POST` to `/rpc`, is the fallback.
- **Safety stop:** set-up also turns on the switch's own `auto_off` with `auto_off_delay: 1` through `Switch.SetConfig`, so a chime cannot stay on if the iPad disappears.
- **Password:** if `auth_en` is true, use HTTP digest with SHA-256. The user is always `admin` and the realm is the device id. Keep the password in the keychain. Never log it.
- **Addresses change.** Store the device `id`, not the IP address, and look it up again when a call fails.

A ring counts as **rang** only when the switch replies with success. It can't prove that anyone heard it.

## Safety

Use low-voltage chimes only, and follow the maker's instructions. Never wire a bell output to a door lock.

Sources: [Switch](https://shelly-api-docs.shelly.cloud/gen2/ComponentsAndServices/Switch/), [sign-in](https://shelly-api-docs.shelly.cloud/gen2/General/Authentication/), [finding devices](https://shelly-api-docs.shelly.cloud/gen2/General/mDNS/), [Shelly 1 Gen4](https://shelly-api-docs.shelly.cloud/gen2/Devices/Gen4/Shelly1G4/)
