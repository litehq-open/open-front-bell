# Connection guide, version 1

`openapi.yaml` in this folder lists every message the app and a connected system may exchange. If a message is not there, the app does not send it. This guide is a draft until version 1.0 of the app.

## How it works

- **The app always makes the call**, over HTTPS. A connected system never needs a way into the building.
- **Connecting** works like signing in on a TV. The app asks for a code and shows it, someone with permission enters that code in the connected system, and the app then collects a key for one door.
- An iPad used on its own can connect from Settings. It keeps its bell account and its bells. The companies then come from the connected system.
- **Settings** come from the connected system. The app asks for them every 5 minutes, before it sends `health` and any waiting details. It sends `If-None-Match`, so a system can answer `304` when nothing changed. The app keeps the last copy, so the first screen and the bells still work when the connection is down.
- **A ring** goes to the bell directly. The app also tells the connected system, which decides who to alert.
- **An answer** is read by asking about that ring every 2 seconds, for as long as `wait_seconds` says.
- **A cancelled ring** is told with `DELETE /rings/{ring_id}`, when the visitor taps Cancel or Choose another company. The system answers `204` always, also for a ring it does not know or one that was already answered. Details already sent stay valid. When the screen goes back by itself the app sends nothing: the system ends a ring by itself after 10 minutes. An older system may answer `404` or `405`; the app takes that as received.
- **Details** are sent once and may be sent again with the same id if the reply was lost. The system must treat a repeat as the same message. The app deletes its copy after a success reply.
- **People at the door** are optional and off by default. When `people` in the settings is `search` or `list`, `GET /people` with `q` (the text as typed must be 3 to 80 characters) answers at most 10 people, in name order, with name and company only. The whole of `q` is compared with the name: a person matches when the name begins with `q`, or when the name from the start of any later word in it begins with `q`. Words are separated by spaces; a later word starts after a space, so a hyphen does not start a word. So `lee m` finds Lee Moore and Ann Lee Moore, and `moore lee` finds nobody; `riv` finds Sam Rivers, and `ivers` does not. Capitals are ignored, accents are not: `Jose` does not find José. Leading and trailing spaces of `q` are ignored when comparing; spaces inside `q` are compared as typed. Without `q`, `GET /people` answers only when `people` is `list`: the people at the door, at most 300, in name order. Without `q` in mode `search`, with 1 or 2 characters, or with more than 80 characters, the system answers `422`. `people: off`, `people` absent, and a system without this path answer `404`; the iPad then searches companies only. A person id belongs to this iPad and location only: an id from another iPad or location is unknown (`404`). A ring or details for a person carry `person_id`, and either may carry `person_id` without `company_id`; a ring or details with neither is `422`. The system sends at most one ring mail per person in five minutes; the in-app alert is always shown. Old systems keep working: a system without `/people`, or without `people` in its settings, means the iPad searches companies only.

## What is never sent

- The names, emails or phone numbers of people who work in the building. A company's `phone` in the settings is its business number, never a person's.
- Bell passwords. They are typed into the iPad and stay in its keychain.

## The phone page

Someone in the company with permission uses this page on a phone. The connected system decides who to alert when a ring arrives.

To approve an iPad, a signed-in person types the 6-number code shown on the iPad. A code lasts 10 minutes and works once. The system limits attempts. If the system sends `approve_url`, it must use HTTPS on the same host. The page never shows `claim_token` or a device key.

A new ring shows the company, where the visitor is, when it rang, and what happened to the bell: `rang`, `failed` or `none`. The page offers “On my way” (`coming`) and “Can't come now” (`cannot_come`). The iPad asks `GET /rings/{ring_id}` every 2 seconds to read the answer. The page does not show a ring as answered until the system has stored the answer. When the visitor cancels, the page says so and no longer offers an answer.

The page shows details left by visitors: their name and any phone, email or message they chose to leave. It shows the ring they came from, if any. Never put visitor details in logs (rule 4).

The page lists connected iPads without showing their keys. The pretend system shows the first 8 characters of each key's hash. The page can switch off one iPad or all iPads. The system then answers `401` for that key, and the iPad forgets the key and visitor details. If it has its own setup, it goes back to its own front door at once. Otherwise it returns to the start screen (rule 2).

The pretend system's page at `/` (see `pretend-system/README.md`) is the plain reference. A real phone page needs the same actions, not the same look.

## Rules for a connected system

1. Keys belong to one iPad and can be switched off one at a time. Store only a hash.
2. Answer `401` when a key is switched off. The app forgets the key and visitor details. If the iPad has its own setup, it goes back to its own front door at once. Otherwise it returns to the start screen. It keeps no way to reconnect by itself.
3. Limit attempts to enter a code. Codes last 10 minutes and work once.
4. Never put visitor details in logs.
5. Ignore fields you do not know, and expect the app to do the same.

## Versions

The app sends `Front-Bell-Guide: 1`. New optional fields can appear within version 1. Anything that breaks an existing system becomes version 2.

Version 1.0.0-draft.2 adds `GET /people`, the optional `person_id` in `Ring` and `Details`, and the optional `people` mode in `Settings`. Old systems keep working: a system without `/people`, or without `people` in its settings, means the iPad searches companies only.
