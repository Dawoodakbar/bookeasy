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
