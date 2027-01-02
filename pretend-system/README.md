# Pretend system

A small stand-in for a connected system, for testing on your own network only. It keeps everything in memory and says so when it starts.

```sh
node pretend-system/system.mjs
node pretend-system/system.mjs --lan   # listen on the local network
```

It listens on `127.0.0.1:8787` by default. Open `http://127.0.0.1:8787/` for the plain page where you approve an iPad and answer rings. The page has a "People at the door" control with `off`, `search` and `list`.

`GET /people` answers with a made-up list of people. The text of `q` as typed must be 3 to 80 characters. The whole of `q` is compared with the name: a person matches when the name begins with `q`, or when the name from the start of any later word in it begins with `q`. Words are separated by spaces; a later word starts after a space, so a hyphen does not start a word. So `lee m` finds Lee Moore and Ann Lee Moore, and `moore lee` finds nobody; `riv` finds Sam Rivers and `ivers` does not. Capitals are ignored, accents are not: `Jose` does not find José. Leading and trailing spaces of `q` are ignored when comparing; spaces inside `q` are compared as typed. It returns at most 10 matches in name order. One or two characters, more than 80 characters, or no `q` in mode `search` answer `422`. Without `q` it returns the list only in mode `list` (at most 300, name order), and answers `404` when people are off or absent. A person id belongs to this iPad and location only. Rings and details may carry `person_id` without `company_id`; a details message with neither answers `422`. The system sends at most one ring mail per person in five minutes, the ring itself is always shown, and the page shows whether a ring mail went out. Company rings without a person are unchanged.

It speaks plain HTTP. The iPad app needs HTTPS for a system, so real iPad tests need a tunnel or a local certificate.
