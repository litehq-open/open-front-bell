# Screens and words

iPad only, iPadOS 17 or later, upright and on its side. Built for people who find technology hard: big targets, few words, no typing to ring a bell.

## Look

- The device's own font. Background `#F4F5F6`, cards white with a 1 pt `#D9DBDF` border, text `#17181C`, second text `#4A4B55`. Corners 4 pt. No shadows or gradients.
- One owner color fills the header and main buttons. Default green `#0F6B4C`. Text on it is white or black, whichever gives at least 4.5 to 1.
- Sizes: title 44 bold, company name 26 bold, body 20, smallest 16. All scale with the iPad's text size. Every target is at least 64 pt high on visitor screens and 44 pt on set-up screens.
- Visitor screens hide the iPad's status bar, because our own time stands in the header. Set-up and settings keep it.
- VoiceOver reads every control. Respect Reduce Motion. State is never shown by color alone.

### Layout

The pictures are the reference: [upright](pictures/upright.png) and [on its side](pictures/sideways.png). Sizes are points on an 820 by 1180 iPad.

- **First and Find a company, upright:** one block of owner color across the top holds the logo and name, the time, the title, the words, and the bell hours at the bottom ("Bells ring 8:00am to 5:00pm, Monday to Friday"). Padding 40. The cards fill the space below it, 36 from the edges.
- **The same on its side:** the owner color is a panel on the left, 372 wide, full height: logo, name and time at the top, title and words in the middle, hours at the bottom. Cards fill the rest.
- **Bell hours line:** if every open day has the same single span and the days are in a row, say "Bells ring 8:00am to 5:00pm, Monday to Friday". Otherwise say today only: "Bells ring today 8:00am to 12:00pm and 1:00pm to 5:00pm".
- **No logo:** a white square, 40 by 40, with the first letter of the name in the owner color.
- **Cards** share the space evenly, at most 220 high (260 for 1 or 2 companies). Name at the top left, where at the bottom left, a bell symbol and "Ring" at the bottom right. The whole card is one button. Company name size: 40 for 1 or 2 companies, 34 for 3 or 4, 28 for 5 to 8, 23 for 9 to 12 and for most visited.
- **Ringing, No answer, Bell problem:** the owner color fills the screen. A large symbol in the middle (bell for Ringing, clock for No answer, bell with a line through it for Bell problem) inside two darker circles, 250 and 164 across. The circles move slowly while the bell rings, not with Reduce Motion, and stand still on the other two. Title 48 and words 24 below it, centered, then the company's phone number, 44 bold, if it has one. Buttons at the bottom, centered, 64 high. On No answer and Bell problem **Ring again** comes first and is filled; **Choose another company** is second, with a border only.
- **Coming:** light screen, a check mark in a dark green circle, the words, a Done button, and "This screen clears automatically."
- **Closed:** like First, but the block or panel is light grey `#DDDFE3` with dark text and a dark "Closed" mark above the title, whatever the owner color. On its own the companies are flat rows: no border, no card, nothing to tap. Connected with details on they stay cards, with an envelope and "Leave a message" where "Ring" stands otherwise.
- **Details, after hours, on its side:** Name and Phone beside each other when settings ask for phone, then Email and Message as settings say, then Send, all in one view while the keyboard is away. Upright there is one field per row, and the page scrolls if it must.
- **The owner's notice,** if there is one, is in a bordered box above the cards. It wraps onto more lines when it is long.
- **At accessibility text sizes** the whole screen scrolls and cards go to 1 column. Nothing is cut off.

## Visitor screens

| Screen | Words | What happens |
|---|---|---|
| First | **Who are you visiting?** Tap the company. We ring the bell in their office and someone comes to open the door. | Header with logo, name and time. Cards with name, where and "Ring", sized to the number of companies: see below. |
| Find a company | **Find a company** Type part of the name, or scroll the list. | Every company in name order, one per row. Back returns to First. Tapping one rings. |
| Ringing | **Ringing Marlow Law.** Please wait here. Someone will open the door. | Cancel. Waits `wait_seconds`, then moves to No answer. Connected with details on: the Details area shares this screen. |
| Coming | **Someone is on the way.** Marlow Law saw your bell. Please wait by the door. | Done. Connected only. Back to First after 20 seconds. |
| No answer | **No answer yet.** Marlow Law may be in a meeting. Please try again. With a phone number: Marlow Law may be in a meeting. You can also call: **555 0100** | On its own: Ring again, Choose another company. Connected: Ring again, Choose another company, and the Details area stays. Back to First after 60 seconds, but never while someone is typing. |
| Bell problem | **We couldn't ring the bell.** Please try again. With a phone number: Please try again, or call: **555 0100** | Ring again, Choose another company. Back to First after 60 seconds. Shown when the bell failed and no system received the ring. Never pretend it rang. |
| Details, after hours | **Leave your details for Marlow Law** | Name, plus phone, email and message as settings say. Message shows while the bell rings, on No answer and after hours as settings say. A link to the privacy text. Clears itself after 90 seconds without a touch. |
| Sent | **Thanks, your details are sent.** | If the connection is down: "Thanks. We'll send your details as soon as the connection is back." |
| Closed | **We're closed right now.** Open again Monday at 8:00am. | On its own, there is nothing to tap. Connected with details on, a card says "Leave a message" and opens Details. |

### Any number of companies

First compare the number of companies with `most_shown`. More than `most_shown` always uses one of the last two rows, whatever the number. Otherwise use the row for that number.

| Companies | Upright | On its side | Order |
|---|---|---|---|
| 1 | One large card | One large card | |
| 2 to 3 | 1 column | 1 column | By name |
| 4 | 1 column | 2 columns | By name |
| 5 to 8 | 2 columns | 2 columns | By name |
| 9 to 12 | 2 columns, smaller | 3 columns, smaller | By name |
| More than `most_shown`, most visited chosen | Search box, up to 8 most visited companies in 2 columns, then a button with the real total, for example "See all 30 companies" | The same | As the owner set them |
| More than `most_shown`, none chosen | Search box, then the full list, one per row, no button | The same | By name |

- Up to `most_shown` companies, every one is on the first screen with no scrolling at the normal text size. Larger text may scroll.
- None chosen also means that no chosen id matches a company in the list.
- With `most_shown` companies or fewer, the most visited order is not used.
- Never show more most visited cards than `most_shown`.
- Search looks at company names only, ignores capitals and accents, and finds any part of a name. Nothing found: **Nothing found.** Check the spelling, or clear the box to see every company.
- People's names are never listed or searchable at the door.
- The search box is empty again for the next visitor: on returning to First, after a ring, and after 60 seconds without a touch.

### Details area, while the bell rings

A bell cannot talk back, so nobody can answer until they reach the door. A connected iPad uses that wait: the bell and its words fill the top of the screen (the left when on its side), and a short form fills the rest.

- Words: **Tell them who's here.** If you'd like to, while you wait. The bell is already ringing. After No answer they become **Leave your details.** So Marlow Law can get back to you.
- Name, then phone, email and message as settings say; message is last when shown. A required message is needed while the bell rings, on No answer and after hours, so it stops Send, never the ring or the answer. No sliding, no extra step to open it. The ring never waits for the form.
- After Send: **Thanks, your details are sent.** The bell part carries on as before.
- What is typed stays when Ringing becomes No answer or the visitor taps Ring again. It is cleared, unsent, on Cancel, Choose another company, Someone is on the way, or 90 seconds without a touch.
- Nothing is sent before Send is tapped.
- After hours the same fields and the same rule apply: message shows as settings say, and a required message blocks Send.
- An iPad used on its own has nowhere to send details, so it shows no form. Its first screen says "Ringing a bell needs no details from you." That sentence is not shown when details are on.

"Someone is coming" appears only after a real answer. The app never guesses.

## Set-up and settings

Start: "Let's set up your front door" with **Use it on its own** and **Connect it to a system**.

On its own, 3 steps: name, logo and color; companies and bells, with Test beside each bell and an optional business phone number for each company (at most 40 characters, never a person's); bell hours and a 6-number PIN. Then a reminder to turn on Guided Access.

Settings open by holding the logo for 5 seconds, then the PIN. Five wrong PINs mean a one-minute wait.

Settings is a frame around seven pages, in this order: **Overview**, **Companies**, **Bells**, **Opening hours**, **Building**, **PIN** and **Connection**.

- **Side menu on its side:** a menu on the left lists the pages in order. Each row has the page name and one short state line ("4 companies", "1 without a bell", "5 days a week", "Set", "Works on its own", the building name, and "Everything works" or "Look at 1 thing" for Overview). A row that needs a look says so in words, not only in color. **Hide menu** and **Show menu** at the top left hide and show the menu, and the choice is remembered between launches. The chosen row is marked.
- **Page button and arrows:** upright there is no side menu. A button at the top left shows the page and its place, for example "Bells, 3 of 7", between a left and a right arrow. The arrows go to the page before and after and are grey at the ends. The button opens the same page list as the side menu. On its side with the side menu hidden, the same button shows.
- **Before and Next:** when there is no side menu (upright, or hidden on its side), each page ends with **Before: <page>** and **Next: <page>**, only the one that exists on the first and last page.
- **Swipe:** a swipe left or right goes to the next or previous page, with the same limits as the arrows. It never changes page while a field is being typed in, never starts on a switch, and never starts in the screen edge iPadOS uses for its own gestures.
- **Back to the front door:** top right on every page.
- **Accessibility text sizes:** the upright form (no side menu, page button, Before and Next) is used on its side too.
- **Overview:** rows for bells, network, opening hours and PIN each say in words whether it is good or needs a look, with a button to the right page; below are **Check everything** and **Ring a test**.
- **Companies:** the list of companies. **Edit** opens one company (name, where to find them, business phone, **Remove**, **Done**); **Add a company** is at the end. Bells are not chosen here.
- **Bells:** one row per company with its bell and **Test**; then how long a bell rings; then the bell account with **Find bells**.
- **Opening hours:** one button for the week (for example "Monday to Friday, 9:00am to 5:00pm"), then seven rows with a switch and the times; a second time on a day stays possible. Closed dates below are written as "Friday 26 March".
- **Building:** a preview of the top of the first screen, the building's name, color, welcome words, notice and time zone.
- **PIN:** the new PIN, typed twice.
- **Connection:** on its own or connected, connect or disconnect, and the app version, for example "Version 1.0 (build 57)".

Every change is saved at once, as in the set-up. Typed text is saved on **Done**, on leaving the field and on leaving the page, and choosing another row never loses what was typed.

Every dropdown in Settings uses one shared choice menu: a field 52 points high with the value in bold and an arrow that turns when open. Its list is a white card with a soft shadow; rows are at least 56 points high, the chosen one is tinted in the owner color with a check mark, and a second small line helps where it does ("Used by Marlow Law", "1 without a bell"). Choices that cannot be taken are grey and say why. It opens upward when there is no room below, closes on a tap outside, scrolls to the chosen row, never covers its own field, and works with VoiceOver and a keyboard. Times are chosen in steps of 15 minutes. The set-up screens keep their own dropdowns until issue #51 rebuilds the set-up with this menu.

When connected, companies, opening hours and the look come from the system. Those pages are readable and say in one line where to change them.

When connected, the **Connection** page also shows the system, the door, the last contact in plain words ("2 minutes ago"), whether the bells can be reached, how many details are waiting, and **Update now**. The bell account and **Find bells** work there too. Found bells are reported to the system at once and ring without restarting the app. The system decides which company has which bell.

The iPad asks the system for settings every 5 minutes. New settings that arrive while a bell rings or somebody types wait until the first screen is back.

Connected, but no settings yet: **Connected. Waiting for the settings.** with **Try again**. The iPad also asks by itself after 5, 15 and 60 seconds, then every 5 minutes.

An iPad that connects without a PIN is asked for one right after connecting, because Settings cannot be opened without it.

**Check everything** on Overview opens a screen with what the app knows about itself, in plain words: version and build, how many companies, which have no bell, PIN, bell account, waiting details, last contact, and for each bell whether it is the iPad's own or from the connected system, whether it answered and how fast. The check never rings a bell. **Ring a test** on Overview rings the first company's bell, and **Ring a test** beside a bell on Check everything rings that bell; both ring as a visitor's ring does and tell no connected system. While it rings the button is **Cancel**; Cancel and Back both stop the bell.

In own mode, the **Connection** page has a **Connect it to a system** button. The connect screen first says: "This iPad keeps its bell account and its bells, and the companies will come from the system." Cancel and an expired code return to the same Settings screen. Disconnect or a system switch-off returns to the own visitor screen at once when a complete own setup is saved; otherwise the app returns to the start screen.
