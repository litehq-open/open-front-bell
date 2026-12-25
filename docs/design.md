# Screens and words

iPad only, iPadOS 17 or later, upright and on its side. Built for people who find technology hard: big targets, few words, no typing to ring a bell.

## Look

- The device's own font. Background `#F4F5F6`, cards white with a 1 pt `#D9DBDF` border, text `#17181C`, second text `#4A4B55`. Corners 4 pt. No shadows or gradients.
- One owner color fills the header and main buttons. Default green `#0F6B4C`. Text on it is white or black, whichever gives at least 4.5 to 1.
- Sizes: title 44 bold, company name 26 bold, body 20, smallest 16. All scale with the iPad's text size. Every target is at least 64 pt high on visitor screens and 44 pt on set-up screens.
- VoiceOver reads every control. Respect Reduce Motion. State is never shown by color alone.

## Visitor screens

| Screen | Words | What happens |
|---|---|---|
| First | **Who are you visiting?** Tap the company. We ring the bell in their office and someone comes to open the door. | Header with logo, name and time. Cards in 2 columns upright, 3 on its side, in name order: name, where, "Ring". Scrolls when long. Search appears above 24 companies. |
| Ringing | **Ringing Marlow Law.** Please wait here. Someone will open the door. | Cancel. Waits `wait_seconds`, then moves to No answer. Connected with details on: the Details area shares this screen. |
| Coming | **Someone is on the way.** Marlow Law saw your bell. Please wait by the door. | Connected only. Back to First after 20 seconds. |
| No answer | **No answer yet.** Marlow Law may be in a meeting. | On its own: Ring again, Choose another company. Connected: Ring again, Choose another company, and the Details area stays. Back to First after 60 seconds, but never while someone is typing. |
| Bell problem | **We couldn't ring the bell.** Please call or try again. | Shown when the bell failed and no system received the ring. Never pretend it rang. |
| Details, after hours | **Leave your details for Marlow Law** | Name, plus phone, email and message as settings say. A link to the privacy text. Clears itself after 90 seconds without a touch. |
| Sent | **Thanks, your details are sent.** | If the connection is down: "Thanks. We'll send your details as soon as the connection is back." |
| Closed | **We're closed right now.** Open again Monday at 8:00am. | On its own, cards do nothing. Connected with details on, a card opens Details. |

### Details area, while the bell rings

A bell cannot talk back, so nobody can answer until they reach the door. A connected iPad uses that wait: the bell and its words fill the top of the screen (the left when on its side), and a short form fills the rest.

- Words: **Tell them who's here.** If you'd like to, while you wait. The bell is already ringing. After No answer they become **Leave your details.** So Marlow Law can get back to you.
- Name, then phone and email as settings say, then Send. No sliding, no extra step to open it. The ring never waits for it.
- After Send: **Thanks, your details are sent.** The bell part carries on as before.
- What is typed stays when Ringing becomes No answer or the visitor taps Ring again. It is cleared, unsent, on Cancel, Choose another company, Someone is on the way, or 90 seconds without a touch.
- Nothing is sent before Send is tapped.
- An iPad used on its own has nowhere to send details, so it shows no form.

"Someone is coming" appears only after a real answer. The app never guesses.

## Set-up and settings

Start: "Let's set up your front door" with **Use it on its own** and **Connect it to a system**.

On its own, 3 steps: name, logo and color; companies and bells, with Test beside each bell; bell hours and a 6-number PIN. Then a reminder to turn on Guided Access.

Settings open by holding the logo for 5 seconds, then the PIN. Five wrong PINs mean a one-minute wait. When connected, companies, hours and look come from the system, and the iPad shows them without editing.
