# Connection guide, version 1

`openapi.yaml` in this folder lists every message the app and a connected system may exchange. If a message is not there, the app does not send it. This guide is a draft until version 1.0 of the app.

## How it works

- **The app always makes the call**, over HTTPS. A connected system never needs a way into the building.
- **Connecting** works like signing in on a TV. The app asks for a code and shows it, someone with permission enters that code in the connected system, and the app then collects a key for one door.
- **Settings** come from the connected system. The app keeps the last copy, so the first screen and the bells still work when the connection is down.
- **A ring** goes to the bell directly. The app also tells the connected system, which decides who to alert.
- **An answer** is read by asking about that ring every 2 seconds, for as long as `wait_seconds` says.
- **Details** are sent once and may be sent again with the same id if the reply was lost. The system must treat a repeat as the same message. The app deletes its copy after a success reply.

## What is never sent

- The names, emails or phone numbers of people who work in the building.
- Bell passwords. They are typed into the iPad and stay in its keychain.

## Rules for a connected system

1. Keys belong to one iPad and can be switched off one at a time. Store only a hash.
2. Answer `401` when a key is switched off. The app then drops back to its set-up screen and forgets the key and all visitor details. It keeps no way to reconnect by itself.
3. Limit attempts to enter a code. Codes last 10 minutes and work once.
4. Never put visitor details in logs.
5. Ignore fields you do not know, and expect the app to do the same.

## Versions

The app sends `Front-Bell-Guide: 1`. New optional fields can appear within version 1. Anything that breaks an existing system becomes version 2.
