# BookEasy build log

What was built, how, and the ideas behind the code. A new section is added after
every phase.

**Each section has:** what's done, how it was built, code patterns, problems and
fixes, test results, what's left.

---

## Phase 1: accounts (24 December 2026)

### What's done
- Sign up as a customer or an owner, log in, log out
- Stay logged in after closing or reloading the app
- A different home screen for each role
- Clear messages for a wrong password, a used email, too many tries, no connection

### How it was built
1. The API was written first, in `api.md`.
2. `backend-dev` and `flutter-dev` built their halves at the same time. The app was
   tested with a fake API, so neither had to wait.
3. `code-reviewer` read everything and reported 10 points.
4. The developers fixed the main ones.
5. The real app and backend were tested together in a browser.

### Code patterns in the backend

**1. Hand things in (dependency injection).** `createApp` is given the database
instead of creating it, so tests can hand in a test database.

```ts
createApp({ ...config, pool })
```

**2. Check input at the door.** A schema describes valid input. After this line, the
rest of the code can trust the data.

```ts
const input = parseBody(signupBody, req.body);
```

**3. One place for errors.** Code anywhere throws an `ApiError`. One handler turns it
into the JSON shape from `api.md`. Unknown errors never show their details.

```ts
throw new ApiError(409, 'EMAIL_TAKEN', 'An account with this email already exists');
```

**4. The database has the last word.** Asking "is this email free?" and then saving
leaves a gap where two people can both be told yes. So we just save, and a unique
index refuses the second one. Booking will use the same idea.

**5. Do not leak hints.** For an unknown email we still check a decoy password, so
the answer takes about as long and does not reveal who has an account.

### Code patterns in the app

**1. The app is always in exactly one state.** A sealed class lists every state, and
`switch` must handle all of them or the code does not compile.

```dart
switch (auth.state) {
  AuthRestoring()     => RestoringScreen(),
  AuthRestoreFailed() => RestoreFailedScreen(...),
  AuthSignedOut()     => LogInScreen(...),
  AuthSignedIn()      => HomeScreen(...),
}
```

**2. A controller holds the logic (ChangeNotifier).** Screens call
`auth.logIn(...)`. The controller changes state and tells the screens to redraw.

**3. Swappable parts (interface).** `TokenStore` says what storage can do. The app
uses secure storage, tests use a fake that can fail on purpose.

**4. Ignore late answers.** Every action gets a number. If an answer arrives and its
number is old, it is dropped. This stops a slow reply from logging you back in
after you log out.

```dart
final operation = ++_operation;
final result = await request();
if (operation != _operation) return;
```

### Problems and fixes
| Problem | Fix |
|---|---|
| Port 3000 was used by another account on this Mac | BookEasy uses 3100 |
| The database would not start without a language setting | `scripts/db.sh` sets it |
| A broken device storage could trap the user | "Log in again" always works |
| Behind a proxy, everyone would share one login limit | `TRUST_PROXY_HOPS` setting |

### Test results
Backend 65 of 65, app 58 of 58. Checked by hand in a browser for both roles.

### What's left
- Logging out does not cancel the token on the server (Phase 8)
- Password reset and email confirmation (Phase 8)
- Not tried on iPhone or Android (Phase 8)

---

## Phase 2: business setup (25 December 2026)

### What's done
- An owner sets up a practice: name, address, time zone, currency
- Services with length and price: add, edit, remove
- Staff with the services they offer: add, edit, remove
- Weekly hours, with breaks and "copy to other days"
- Days off, as whole days
- Works on phone and desktop widths

### How it was built
1. All 17 new API paths and their rules were written in `api.md` first.
2. Both developers built at the same time, as in Phase 1.
3. `code-reviewer` checked the backend (3 small points), then the app (8 points).
4. Everything was fixed, then tested by hand as a real owner, including switching
   the backend off in the middle of a save.

### Code patterns in the backend

**1. Your business comes from your login.** The app never sends a business ID. The
server finds it from the token, and every query filters by it. Someone else's ID
simply finds nothing and gives 404.

```sql
UPDATE staff SET name = $3
WHERE id = $1 AND business_id = $2 AND archived_at IS NULL
```

**2. All or nothing, one at a time.** Saving a staff member changes several rows.
`changeBusiness` puts them in one transaction and locks the business first, so two
saves at once run one after the other instead of mixing.

```ts
await changeBusiness(pool, businessId, async (db) => { ... });
```

**3. Archive, do not delete.** Removing sets `archived_at`. Lists leave it out, but
old appointments will still know who and what they were for.

**4. Local dates and times stay as text.** "9:00" and "29 December" have no time
zone. Turning them into a JavaScript `Date` would add one and could shift the day.

### Code patterns in the app

**1. Write loading once.** `LoadController` gives every screen the same three states:
`Loading`, `LoadFailed`, `Loaded`. Each list only says how to fetch its data.

**2. Write the form frame once.** `EditorScreen` handles double taps, keeping what
was typed, and "discard your changes?" for every form.

**3. One client per login.** `SessionClient` adds the token to every call and reports
an expired login, so no screen has to think about it.

**4. Money as whole numbers.** `49.99` becomes `4999` by reading the digits.
Computers cannot store 49.99 exactly as a decimal number, so sums would drift.

**5. "No answer" does not mean "not saved".** If the connection drops during a save,
the app checks the list before sending again, so nothing is added twice.

### Problems and fixes
| Problem | Fix |
|---|---|
| A lost connection could add an item twice | Save checks the list first |
| Editing staff could drop a service added on another device | The list is reloaded first |
| An old login could return if the device cannot save logins | The old one is erased, with retries |
| `49,99` was refused, but some phones only have a comma | Accepted as a decimal |
| The browser showed an old copy after a rebuild | `scripts/serve_app.py` makes it check |
| The time zone list says "Calcutta" | The app shows and finds "Kolkata" |

### Test results
Backend 187 of 187, app 136 of 136. Checked by hand in a browser.

### What's left
- A very late request can still add a duplicate. Only the server can fully stop
  this. Booking is protected by the double-booking rule instead.
- Half days off
- Not tried on iPhone or Android (Phase 8)

---

## Phase 3: find a dentist and see free times (25 December 2026)

### What's done
- Customers search by name or address, or type a dentist's 6-character code
- They choose a service, a staff member or "Anyone available", a day and a time
- Free times up to 90 days ahead, always in the practice's own time
- Owners see their code, whether customers can find them, what is missing, and a preview
- Limits: 50 staff and 100 services per practice, 120 requests a minute per person
- Booking itself is Phase 4. The last page says that nothing is booked yet.

### How it was built
1. The rules went into `api.md` first, on a separate Git branch.
2. Both developers built at the same time.
3. `code-reviewer` checked the backend (3 points), then the app (8 points, 1 serious).
4. Tested by hand as a customer on the iPhone simulator and as an owner in the browser.

### Code patterns in the backend

**1. Do the maths apart from everything else.** `slots.ts` knows nothing about the
database or the internet: working hours and busy times go in, start times come out.
So it can be tested with 3,000 random days in a moment.

```ts
freeStarts(working, busy, durationMs, after)   // gives a list of start times
```

**2. One meaning of "bookable".** One query in `bookable.ts` decides it. The search,
the practice page, the code, the free times and the owner's page all use it, so they
can never disagree.

**3. Few questions to the database.** Three queries load the clock rules, working
hours and appointments for the whole period, not one per day or per person.

**4. Clock changes.** Some countries move their clocks twice a year. PostgreSQL gives
the rules, and the code counts in real minutes, so an hour is always an hour.

### Code patterns in the app

**1. Late answers are ignored.** Type "sm", then "smile": if the answer for "sm" comes
last, it must not replace the newer one. Every request has a number, and only the
newest counts.

**2. Stop when the page closes.** Work that is still running checks whether its page is
still open before it goes on.

**3. Two kinds of time.** `startsAt` is the exact moment, for the computer. `startTime`
is what the practice's clock shows, for people. The app never converts one to the
other, so a phone set to another country still shows the right time.

**4. Load a bit at a time.** Two weeks are loaded first, and more only when needed.

### Problems and fixes
| Problem | Fix |
|---|---|
| Pressing Back while days loaded made the app ask the server without end | It stops when the page closes |
| A fake practice with thousands of staff could slow the server for everyone | Limits, and faster code |
| A page left open offered times that had passed | It updates every minute |
| A new price or length was not shown after a refresh | The practice and its times load together |
| Pressing Back after "not available" left old information | The list and status are always checked again |
| A failed check showed the old status as if it were true | It says it could not check, with Retry |
| Pulling down in empty space did nothing (found by hand) | The page now fills the screen |

### Test results
Backend 278 of 278, app 203 of 203. The example in `spec.md` gives exactly 9:00,
10:30, 10:45 and 11:00 on the real backend.

### What's left
- A time on screen is not reserved. Phase 4 must check it again when booking.
- The Copy button could not be checked, because the test browser blocks copying
- Very busy practices send large answers. Compress them before going online (Phase 8).
- Not tried on a real phone or with a real screen reader

## Error handling (25 December 2026)

### Why
Creating an account failed with "We did not hear back from BookEasy". The code was
fine: the server had been stopped. But the message did not say so. Now every problem
has its own code on the server and its own message in the app.

### What's done
- 21 error codes, listed under "Errors" in `api.md`
- Every wrong field is marked at once, not only the first
- "Server off", "database off" and "one request got lost" have different messages
- What you typed stays in the form, with a Try again button
- "Too many tries" counts down on the button
- Unexpected errors show a number that finds the cause in the server's log
- `scripts/start.sh` starts everything with one command

### How it was built
1. The codes went into `api.md` first.
2. Both developers built at the same time.
3. `code-reviewer` found 11 problems in the backend and 11 in the app, and some weak tests.
4. Each error was then caused on purpose, in the browser and on the iPhone simulator.

### Code patterns in the backend

**1. One table of errors.** A code that is not in the table does not even compile, and
a test compares the table with `api.md`.

```ts
throw new ApiError('EMAIL_TAKEN')   // the table knows the status and the words
```

**2. One way out.** Every error leaves through `sendError`. It adds the error number
and writes one line in the log.

**3. The database's rules become clear answers.** If two people sign up with one email
at the same moment, the database refuses the second. `RULE_ERRORS` turns that into
`EMAIL_TAKEN` instead of "something went wrong".

**4. Nothing waits forever.** All time limits are in `timeouts.ts`. Every save goes
through `inTransaction`: everything is saved, or nothing.

**5. Safe logs.** The log never contains passwords, tokens, emails or what people typed.

### Code patterns in the app

**1. One place for words.** `error_messages.dart` turns codes into sentences. Screens
never write their own.

**2. Ask before blaming.** When no answer comes, the app asks `/health` once. That is
how it knows whether the server or only the database is off.

**3. One controller for all forms.** `form_controller.dart` marks fields, moves to the
first mistake and runs the countdown.

**4. Never claim what we don't know.** If the answer to a save is lost, the app says it
"may" be saved, and checks the list before trying again.

### Problems and fixes
| Problem | Fix |
|---|---|
| Server off gave a vague message | It says BookEasy may be switched off |
| Database off looked like a bug | It has its own code and message |
| A save could still happen after the user was told it failed | The server checks the time again just before saving |
| "Your earlier try probably worked" could be false | The message is now true in both cases |
| An unexpected error at start left the loading circle forever | A message with Try again |
| The login error could be off the screen on small phones | It is just above the button, and scrolls into view |
| A network page could log you out | Only BookEasy's own answer can do that |

### Test results
Backend 353 of 353, app 314 of 314.

Tried by hand in the browser: empty form, server off, database off, trying again, wrong
password, too many tries, and an email that is already used. On the iPhone simulator:
wrong password with the keyboard open. The other errors are covered by tests only.

### What's left
- With no answer at all, the message can take up to about 19 seconds
- In rare cases a save can still finish after a time-out, so the app says "may be saved"
- While "too many tries" is counting, a new search still sends a request
- Not tried on a real phone. Notes for going online are in `phases.md`, Phase 8.

## Phase 4: booking (27 December 2026)

### What's done
- Customers book, see their upcoming and past appointments, reschedule and cancel
- Changes are allowed until 24 hours before. Booking closer than that shows a warning first.
- The price, currency and length are saved with each booking
- At most 10 upcoming appointments per customer
- Owners cannot remove staff or a service with upcoming appointments, and hear how many
  appointments stay booked when they add days off

### How it was built
1. The rules went into `api.md` first, including what happens when things go wrong.
2. The server and the app were built at the same time.
3. A review found no double bookings and no way to see other people's appointments. It
   found 4 certain and 4 rare problems. 4 are fixed; the others are under "What's left".
4. Tested on the real server, in the browser and on the iPhone simulator.

### Code patterns in the backend

**1. Take turns.** Before a booking is checked, it locks the practice. Everyone else who
wants to book or change something there waits a moment, so nobody decides with old
information. The lock on the customer always comes first: if some requests locked in the
other order, two of them could wait for each other forever.

```ts
await lockCustomer(db, customerId);          // always first
await lockBusiness(db, input.practiceId);    // then the practice
```

**2. Two guards.** The code checks first. If it ever misses something, the database's
`no_overlap` rule still refuses a double booking.

**3. One ID per booking.** The app makes a `requestId` once and sends the same one when it
tries again. The server knows it already, and shows the booking instead of making another.

**4. One calculation of free times.** `openSlots.ts` makes the list that people see, and
also checks the booking. So the two can never disagree.

### Code patterns in the app

**1. One confirm form.** `confirm_form.dart` is used for booking and for moving: details,
warning, one button that sends once.

**2. Three answers, not two.** Yes, no, and "we don't know". When the answer gets lost, the
app says "may be booked", and asks before you leave the page.

**3. The server's clock decides.** The app shows what it is told about time zones and the
24 hours, and does not work out local times itself.

### Problems and fixes
| Problem | Fix |
|---|---|
| The currency could change just before booking, without a notice | The app sends the currency too, and shows the new one first |
| Leaving after a lost answer could lead to a second booking | The app asks first, and points to My appointments |
| "Can be changed until" could be an hour wrong when clocks change | The server sends that time |
| Screen readers did not hear "Your appointment is booked" | The shared card announces itself |
| No test noticed locks in the wrong order | A new test, which failed when the order was changed on purpose |

### Test results
Backend 424 of 424, app 384 of 384. On the real server, two people booked the same time
20 times: each time exactly one got it. One booking sent 5 times at once was made once. An
answer thrown away on purpose, and then Try again, gave one booking.

### What's left
- Owners cannot see or cancel appointments yet. That is Phase 5.
- If the app closes before the answer arrives, it forgets the booking's ID. Look in My
  appointments before booking again. Saving the ID on the phone is planned for Phase 8.
- Rare: a phone with a wrong clock can miss the 24-hour warning before booking, and if the
  owner changes the practice's time zone at that moment, the page can show the old clock time
- Not tried on a real phone

## Phase 5: owner calendar (28 December 2026)

### What's done
- Owners see a day or a week, for everyone or for one staff member. It updates by itself
  every minute.
- They add people who call or walk in: a name, a phone number if they have it, and a time
- They mark an appointment as completed or no-show once it has started, and can undo that
- They can move or cancel any appointment at any time. The 24-hour rule is only for customers.
- The calendar is now the first page when a practice can be booked

### How it was built
1. The rules went into `api.md` and `spec.md` first.
2. Then the server with its tests, and then the app with its tests.
3. The code was read again by the same Claude that wrote it. The separate reviewer agent
   was not used this time.
4. Tested on the real server, in the browser and on the iPhone simulator.

### Code patterns in the backend

**1. Share the steps, keep the rules apart.** Customers and owners both book, move and
cancel. Those steps are in `appointmentChanges.ts` once. Each side only adds its own rule:

```ts
requireChangeable: () => requireBooked(old)      // owner: it must still be booked
requireChangeable: () => requireChangeable(old)  // customer: also 24 hours before
```

**2. The same queue.** The owner's booking waits for the same lock as a customer's. So the
two can never take the same time.

**3. A guest is an appointment without an account.** There is no fake customer. The name and
phone are saved with the appointment itself.

**4. A quarter of an hour of grace.** Somebody at the desk at 10:10 can still get 10:00.
Only owners see that time.

### Code patterns in the app

**1. One page, two users.** The pages for choosing a time, confirming and rescheduling are
the same ones customers use. They get told who is using them, and change the words.

**2. A shared base.** `BookedTime` holds what both see of an appointment. `Appointment` adds
the practice for customers, and `OwnerAppointment` adds the person for owners.

**3. Filter on the phone.** The server sends the whole week once. Choosing another day or one
staff member needs no new request, so it is instant.

### Problems and fixes
| Problem | Fix |
|---|---|
| On an iPhone the buttons were below the screen, and nothing showed that | Shorter details, and a test that the buttons are on the first screen |
| "Today" did not work while another week was loading | The app remembers what day it is |
| An open page did not notice that the appointment had started | It checks every minute |
| The message for staff who cannot be removed did not say what to do | It points to the calendar |
| The backend tests took 32 seconds | Four groups run at once, each with its own database: 10 seconds |

### Test results
Backend 463 of 463, app 415 of 415. On the real server, a customer and the owner took the
same time 20 times: each time exactly one got it. One walk-in sent 5 times at once was
booked once.

### What's left
- BookEasy does not tell customers when the owner moves or cancels. The app shows the owner
  the phone number or email instead. Messages come in Phase 7.
- A no-show keeps its time taken. To give the time away, cancel the appointment instead.
- Closing the app before the answer arrives is still like in Phase 4: look in the calendar
  before adding the booking again
- Not tried on a real phone

## Phase 6: stats (28 December 2026)

### What's done
- Owners have a new page, Stats. It counts bookings, completed visits, no-shows, cancelled
  ones, those still to come, and visits nobody has marked yet.
- It says which hour of the week is busiest, and compares hours and weekdays with bars
- The period is 7 days, 4 weeks, 12 weeks, or dates the owner chooses, up to 366 days
- A button goes to the first day with a visit that still has to be marked

### How it was built
1. The rules went into `api.md` first: what counts, and on which day.
2. Then the server with its tests, and then the app with its tests.
3. The code was read again by the same Claude that wrote it. The separate reviewer agent
   was not used this time.
4. Tested on the real server, in the browser and on the iPhone simulator.

### Code patterns in the backend

**1. Let the database count.** The server does not fetch every appointment. It asks one
question, and gets one row for each hour of the week:

```sql
count(*) FILTER (WHERE status = 'no_show') ... GROUP BY weekday, hour
```

**2. All numbers from one question.** The totals are the sum of those rows. So they always
add up, even when somebody books at that moment.

**3. The practice's clock.** The time is changed to the practice's timezone before the
weekday and hour are taken from it. 9:00 stays 9:00 when the clocks change.

### Code patterns in the app

**1. Bars with their numbers.** `BarList` draws one bar for each hour or day, with the number
next to it. Nobody has to guess a length, and a screen reader reads "Monday: 9 bookings".

**2. Never old numbers for a new period.** Choosing another period shows loading first.

**3. An honest share of no-shows.** It is only of visits that were marked. A page that counted
unmarked visits as "came" would make the practice look better than it is.

### Problems and fixes
| Problem | Fix |
|---|---|
| Flutter's picker for two dates did not fit when typing dates on a phone | Two simple pickers: first day, then last day. The second only offers days that are allowed. |
| "Open the calendar" opened today, not the visit to mark | The server also sends the first day with such a visit, and the button opens it |
| The number cards were not in line with the rest | The same edges for everything |
| The date picker would have been in the code twice | One shared `pickDate` |

### Test results
Backend 486 of 486, app 427 of 427. On the real server the numbers were the same as a count
straight from the database. With 20,000 visits in a year, the answer took 0.03 seconds.

### What's left
- No money and no stats for each staff member. The spec does not ask for them.
- "Busiest" is about the number of bookings, not how long they take
- Not tried on a real phone

## Phase 7: email reminders (28 December 2026)

### What's done
- Customers get a reminder by email 24 hours before their appointment, and again 2 hours before
- They get an email when the owner moves or cancels it
- Owners see on the appointment whether that email is on its way, was sent, or failed
- While we develop, nothing is really sent: each email becomes a file in `backend/outbox/`

### How it was built
1. The rules went into `api.md` and `spec.md`.
2. Then the server with its tests, and then the app with its tests.
3. The code was read again by the same Claude that wrote it. The separate reviewer agent
   was not used this time.
4. Tested on the real server: the emails were made as files and read, and the owner's page was
   tried on the iPhone simulator.

### Code patterns in the backend

**1. A waiting list in the database.** Moving an appointment also saves a row in the table
`emails`, in the same transaction. So there is never a change without its email, or an email
about a change that was not saved. If the mail server is off, the row just waits.

**2. The database stops double reminders.** A reminder is unique for one appointment, one kind
and one start time. The job may try to add it a hundred times; it is there once.

**3. Only one server takes each email.** `FOR UPDATE SKIP LOCKED` means: take the next one that
nobody else is holding. So more servers can share the work later.

**4. Decide what happens when nobody knows.** If the connection breaks while an email is handed
over, it may or may not have gone out. A reminder is then dropped, because it must never come
twice. News about a change is sent again, because missing it is worse.

**5. Look again just before sending.** The job checks that the appointment is still booked at that
time. If not, the reminder is thrown away.

### Code patterns in the app

**1. The server says what happened.** The app does not guess that an email was sent. It shows
`notice`, which comes from the waiting list.

### Problems and fixes
| Problem | Fix |
|---|---|
| The mail library does not say if a connection broke before or after the email was handed over | We notice whether it had started reading the text |
| Two quick moves would give two emails | They become one, which starts from the time the customer knew |
| Booking for this afternoon would give a reminder at once | The appointment remembers when its time was chosen |
| Installing the library removed other systems' parts from the lock file (a known npm bug) | The old lock file was put back, with only the new library added |

### Test results
Backend 525 of 525, app 431 of 431. The tests include a small fake mail server that refuses,
hangs up, and is too busy. Five jobs at the same time sent six reminders, each once.

### What's left
- No email has gone through a real email service yet. That needs an account and a domain (Phase 8).
- Email addresses are not confirmed yet. Do that before real people get emails (Phase 8).
- The first reminder comes when changing in the app has just closed, because both are 24 hours
- "Sent" means that the mail server took it, not that somebody read it
- Guests get nothing. Emails are only in English, and cannot be turned off.

## Phase 8, part A: account safety (28 December 2026)

Phase 8 has three parts: A. account safety, B. going online, C. phones and legal rules.
This is part A.

### What's done
- **Confirm your email:** after sign up a code comes by email. Appointment emails only go to
  confirmed addresses, so nobody can send our emails to a stranger
- **Forgot your password:** a code by email lets you choose a new one
- **Log out everywhere:** for a lost phone
- **Delete my account:** needs the password, and is refused while there are upcoming appointments
- A new page "Your account", behind the person icon at the top

### How it was built
1. The rules went into `api.md`, `spec.md` and `architecture.md`.
2. Then the server with its tests, and then the app with its tests.
3. The code was read again by the same Claude that wrote it. The separate reviewer agent
   was not used.
4. Tried with a test account on the real server: the code was typed on the iPhone simulator, and
   the new password, log out everywhere and deleting were tried in the browser.

### Code patterns in the backend

**1. A code is calculated, not saved.** The table `account_codes` only has a row with an ID. The
code is made from that ID and `JWT_SECRET`. Somebody who steals the database cannot read the codes.

**2. Guessing does not work.** A code has 8 digits, works for 1 hour, and stops after 5 wrong tries.
At most 5 codes are sent per hour.

**3. Do not tell who has an account.** "Forgot password" gives the same answer for every address.

**4. A login has a version number.** The number is in the login token and in the table `users`.
"Log out everywhere" and a new password raise the number, so all older logins stop at once.

**5. Empty a deleted account, but keep the row.** Name, email and password are erased. The row
stays, because the dentist's past appointments and stats still need it. A rule in the database
makes sure that a deleted account has no email or password left.

### Code patterns in the app

**1. A login has an identity.** Confirming the email changes the user, but it is still the same
login. So the app updates the card, and does not start the whole screen again.

**2. One place for "this login has ended".** All account requests go through `_withSession`.
If the server says that the login is over, the login page opens.

### Problems and fixes
| Problem | Fix |
|---|---|
| An owner could delete the account while creating a practice, and leave the practice behind | Both now wait for each other, by locking the user's row |
| The app promised a reminder also to people who get none | It now asks them to confirm their email first |
| Owners were told that BookEasy emails every customer | The server now says for each customer whether it can (`getsEmails`) |

### Test results
Backend 548 of 548, app 448 of 448.

### What's left
- Everybody has to log in once more after this update, because old logins have no version number
- Accounts made before this update also have to confirm their email
- There is no way yet to change an email address or a name. With a wrong address, delete the
  account and sign up again
- No code has gone through a real email service yet (part B)

## New design: Liquid Glass (29 December 2026)

The app looked a little old. It now has a modern look everywhere, with Apple's real Liquid Glass
on iPhones that have it.

### What's done
- **Real glass** (iOS 26 or newer): the menu at the bottom, round buttons at the top, main
  buttons, the Day and Week switch, and pop-ups
- **Apple's own calendar and time wheels** for choosing a date or a time
- **A new look on every page and device:** rounder cards, stronger headings, softer buttons, more
  space, and times in even columns
- Older iPhones, Android and the website have the same look without glass

### How it was built
1. First a small test: one page with real glass, to see if it works in Flutter.
2. Then the shared parts (colours, buttons, pages, pop-ups), and then all screens.
3. Pages were looked at on an iPhone 17 simulator, and some on an older iPhone SE simulator and
   on the website. Later almost every screen was looked at on an iPhone 18 Pro simulator and an
   Android 16 emulator. Those pictures are in the README.
4. The server did not change.

### Code patterns in the app

**1. iOS draws the glass.** Flutter draws its own pixels and has no Liquid Glass. The add-on
`cupertino_native_better` puts real iOS buttons and bars on top of the Flutter page.

**2. One file decides.** `glass.dart` asks "does this phone have glass?". Screens only say
`MainButton(label: 'Save')` and get the right button for the device.

**3. The page keeps clear of the menu.** The page runs on behind the glass menu, so you see it
shine through. `clearOfBars` adds space at the end, so the last item is never hidden.

**4. Easy to use for everybody.** With VoiceOver on, the page stops above the menu, and the
buttons in it are normal Flutter buttons. The same buttons are used with large text.

### Problems and fixes
| Problem | Fix |
|---|---|
| Forms started underneath the title | The space for the bars is now measured inside the page |
| A form that jumps to a mistake hid that field behind the title | Pages no longer run on behind the title, they fade out below it. A test checks this |
| VoiceOver cannot find glass buttons by touch above a list (a known problem in Flutter) | With VoiceOver on, those buttons are not glass |
| On Android and the website, the Day and Week switch seemed to show the wrong one as chosen | The chosen one is now dark, like everywhere else in the app |
| The staff menu in the calendar had its text against the edge | It now uses the same style as the other fields |
| Titles of pop-ups were as small as the text below them (not on glass) | They have a fixed size now |
| The new details card pushed the buttons of an appointment off the screen | The card is more compact |

### Test results
App 459 of 459, of which 8 are new for the glass layout and 3 for the look without glass. The server did not change (548 of 548
before).

### What's left
- Try it on a real iPhone, and with VoiceOver switched on. So far only the layout rule for
  VoiceOver is tested
- Try it on a real Android phone, and with TalkBack. So far only on an emulator
- The add-on is made by other people, not by Apple or Flutter. Check it when iOS or Flutter
  gets a big update
