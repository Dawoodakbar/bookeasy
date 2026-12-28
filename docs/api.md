# BookEasy API

Base URL in development: `http://localhost:3100/api`

- JSON with camelCase names. IDs are UUID strings.
- Times are UTC ISO 8601: `2027-01-12T08:00:00Z`. Dates are `YYYY-MM-DD` in the
  business's timezone. Working hours are local `HH:MM`.
- Money is a whole number of the smallest unit: `priceCents`.
- Send `Authorization: Bearer <token>` everywhere except under `/auth`.
- `GET /health` needs no login: 200 `{ status: "ok" }`, or 503 when the database is down.

## Errors
Every error has the same shape, and every cause has its own code:

```json
{ "error": { "code": "INVALID_INPUT", "message": "Enter a valid email address",
             "requestId": "k3f9x2ab", "fields": { "email": "Enter a valid email address" } } }
```

- The app decides what to do by `code`, never by the text of `message`.
- `fields` is only in `INVALID_INPUT`: every wrong field at once, with its first problem.
  The key is the name in the body or query. `message` is the first of them. A problem
  that belongs to no field has no `fields`.
- `requestId` is in every error, and in the server's log line for it. It is 8 letters and
  digits, and people can quote it when they ask for help.

| Status | Code | When |
|---|---|---|
| 400 | `INVALID_INPUT` | A value is missing or wrong |
| 400 | `INVALID_JSON` | The body is not readable JSON |
| 401 | `WRONG_LOGIN` | Email or password is wrong. Never says which one, or strangers could find out who has an account |
| 401 | `LOGIN_REQUIRED` | No token, a broken one, or the account no longer exists |
| 401 | `SESSION_EXPIRED` | The token was real, but it is too old, or somebody logged out everywhere or chose a new password since |
| 403 | `OWNERS_ONLY` | A customer used an owner path |
| 403 | `CUSTOMERS_ONLY` | An owner used a customer path |
| 404 | `PATH_NOT_FOUND` | No such address in the API |
| 404 | `BUSINESS_NOT_SET_UP` | The owner has no practice yet |
| 404 | `SERVICE_NOT_FOUND`, `STAFF_NOT_FOUND`, `TIME_OFF_NOT_FOUND`, `PRACTICE_NOT_FOUND`, `APPOINTMENT_NOT_FOUND` | It does not exist, was removed, or belongs to someone else. Never says which |
| 409 | `EMAIL_TAKEN` | The email already has an account |
| 409 | `BUSINESS_EXISTS` | The owner already has a practice |
| 409 | `LIMIT_REACHED` | 50 staff, 100 services, or 10 upcoming appointments |
| 409 | `HAS_APPOINTMENTS` | Removing a staff member, service or account that still has upcoming appointments |
| 409 | `SLOT_TAKEN` | The chosen time is not free, or not free any more |
| 409 | `SERVICE_CHANGED` | The price, currency or length is not what the customer saw |
| 409 | `TOO_LATE` | Less than 24 hours before the start, so the customer cannot change it |
| 409 | `TOO_EARLY` | The appointment has not started, so it cannot be completed or a no-show |
| 409 | `APPOINTMENT_CLOSED` | It is cancelled, completed or a no-show, so it cannot be moved or cancelled |
| 413 | `BODY_TOO_LARGE` | More than 16 KB |
| 429 | `RATE_LIMITED` | Too many tries. The `Retry-After` header says how many seconds to wait |
| 500 | `INTERNAL_ERROR` | A bug on the server |
| 503 | `DATABASE_UNAVAILABLE` | The database is off, full or too slow. Trying again later can help |

Server log: one line for each 5xx with time, request ID, method, path without its query,
status, code and the cause; other errors get the same line without a cause. Never log
passwords, tokens, bodies, emails or query values. Clients never see causes, SQL or stack
traces.

## Feature 1: accounts
| Method and path | Body | Returns |
|---|---|---|
| `POST /auth/signup` | `name, email, password, role` | 201 `{ token, user }` |
| `POST /auth/login` | `email, password` | 200 `{ token, user }` |
| `GET /me` | | 200 `{ user }` |

`user` is `{ id, name, email, role, emailConfirmed }`; `role` is `customer` or `owner`.
Names are 1 to 100 characters, emails at most 254, passwords 8 to 256. Emails are saved
and returned in lowercase. A badly formed email gives 400. Never return the password hash.

### Account safety
| Method and path | Body | Returns |
|---|---|---|
| `POST /auth/forgot-password` | `email` | 204, always |
| `POST /auth/reset-password` | `email, code, password` | 200 `{ token, user }` |
| `POST /account/email-code` | | 204 |
| `POST /account/confirm-email` | `code` | 200 `{ user }` |
| `POST /account/log-out-everywhere` | | 204 |
| `POST /account/delete` | `password` | 204 |

Codes:
- A code is 8 digits, sent by email. Spaces and hyphens in it are ignored. It works for 1 hour.
- Sign up sends the first one to confirm the email. `email-code` sends another, or nothing when
  the email is confirmed already.
- One account gets at most one code a minute and 5 an hour, for each of the two purposes. After
  that `email-code` gives `RATE_LIMITED`. `forgot-password` still says 204 and sends nothing,
  or strangers could find out who has an account.
- All codes that are not too old work, because emails can arrive in the wrong order. Using one
  ends the others. After 5 wrong tries a code never works again.
- A wrong, old or used code gives `INVALID_INPUT` for the field `code`. `reset-password` says
  the same for an email without an account.
- The database never holds a code. The server works it out from the ID of its row and
  `JWT_SECRET`.

Confirming:
- People can use everything without it, but **only confirmed addresses get emails about
  appointments**. So nobody can make BookEasy write to a stranger, except for one code.
- `confirm-email` gives 200 for an email that is confirmed already, whatever the code.
- Choosing a new password with a code confirms the email too.
- These emails do not have the name, because anybody can type any name and address at sign up.

Logging out everywhere:
- Every token made before stops working at once, also the one of this request. A new password
  does the same, and then gives a new token.

Deleting:
- A wrong password gives `INVALID_INPUT` for the field `password`.
- Accounts with upcoming appointments give `HAS_APPOINTMENTS`. For an owner this is about the
  practice. They have to be cancelled first, so nobody waits for a visit that nobody knows of.
- The name, email and password are erased for good, and the email can sign up again. The
  appointments stay without them, because they belong to the other side too: the owner sees
  "Deleted customer".
- For an owner, staff, services, hours and days off are removed too, and the names and phone
  numbers of guests are erased. Customers still see the practice in their past appointments.

## Feature 2: business setup
Owners only: a customer gets 403. An owner has one business, found from the token,
so no business ID is sent. Until it exists, every path under `/business` except
`POST /business` gives 404 `BUSINESS_NOT_SET_UP`. An ID that is malformed, archived or belongs to another
business also gives 404.

| Method and path | Body | Returns |
|---|---|---|
| `GET /timezones` (any logged-in user) | | 200 `{ timezones: ["Asia/Karachi", ...] }` |
| `GET /business` | | 200 `{ business }` |
| `POST /business` | `name, address, timezone, currency` | 201 `{ business }`, or 409 `BUSINESS_EXISTS` |
| `PUT /business` | same | 200 `{ business }` |
| `GET /business/services` | | 200 `{ services: [service] }` |
| `POST /business/services` | `name, durationMin, priceCents` | 201 `{ service }` |
| `PUT /business/services/:id` | same | 200 `{ service }` |
| `DELETE /business/services/:id` | | 204 |
| `GET /business/staff` | | 200 `{ staff: [staffMember] }` |
| `POST /business/staff` | `name, serviceIds` | 201 `{ staffMember }` |
| `PUT /business/staff/:id` | same | 200 `{ staffMember }` |
| `DELETE /business/staff/:id` | | 204 |
| `GET /business/staff/:id/working-hours` | | 200 `{ workingHours: [period] }` |
| `PUT /business/staff/:id/working-hours` | `workingHours: [period]` | 200 `{ workingHours }` |
| `GET /business/staff/:id/time-off` | | 200 `{ timeOff: [daysOff] }` |
| `POST /business/staff/:id/time-off` | `startDate, endDate` | 201 `{ daysOff, appointmentCount }` |
| `DELETE /business/staff/:id/time-off/:timeOffId` | | 204 |

- `business`: `{ id, name, address, timezone, currency, code, bookable }`; `code` and
  `bookable` are set by the server (see Feature 3) and ignored if sent
- `service`: `{ id, name, durationMin, priceCents }`
- `staffMember`: `{ id, name, serviceIds }`
- `period`: `{ weekday, startTime, endTime }`; weekday 0 is Sunday
- `daysOff`: `{ id, startDate, endDate }`

Rules:
- PUT replaces the whole thing, so send every field. PUT working hours replaces the
  whole week; `[]` means no working hours.
- Names are 1 to 100 characters, address 1 to 200, both trimmed. Hidden control characters are
  refused with 400, except line breaks in an address.
- `timezone` must be in `GET /timezones`. `currency` is one of `PKR, USD, EUR, GBP,
  INR, AED, SAR, CAD, AUD`. Changing it relabels prices; it does not convert them.
- `durationMin` is 5 to 480 in steps of 5. `priceCents` is 0 to 100000000.
- `serviceIds` has no duplicates and at most 100, all active services of this
  business; otherwise 400. It may be empty.
- A business has at most 50 active staff and 100 active services. Adding another gives
  409 `LIMIT_REACHED`; editing and removing still work. Archived ones do not count.
- Working hours: `endTime` is after `startTime`. Periods on one day must not overlap,
  but may touch. At most 6 per day. Night shifts past midnight are not supported.
- Days off are whole days, both dates included, at most 366 days. Overlapping
  entries are allowed. The list has only entries that have not ended yet, judged by
  today's date in the business's timezone. An `endDate` before today gives 400.
- DELETE on a service or staff member archives it: it disappears from every list and
  from `serviceIds`, but its history stays. While it has upcoming appointments (`booked`
  and not ended yet) the answer is 409 `HAS_APPOINTMENTS` and nothing changes.
- Other changes to services, staff, hours and days off never move or cancel existing
  appointments. `appointmentCount` is how many upcoming appointments that staff member
  has that touch those days, so the app can warn the owner.
- Order: services and staff by name, working hours by weekday then start time, days
  off by start date.

## Feature 3: find a practice and see free slots
For any logged-in user, so owners can preview their own page.

A practice is **bookable** when at least one active staff member has working hours and
offers an active service. All others give 404 here and never appear in the search.

| Method and path | Returns |
|---|---|
| `GET /practices?search=` | 200 `{ practices: [{ id, name, address }], hasMore }` |
| `GET /practices/:id` | 200 `{ practice }` |
| `GET /practices/by-code/:code` | 200 `{ practice }` |
| `GET /practices/:id/slots?serviceId=&staffId=&from=&days=` | 200 `{ today, lastDate, days: [day] }` |

- `practice`: `{ id, name, address, timezone, currency, services, staff }`. `services`
  has the active services offered by someone with working hours. `staff` has
  `{ id, name, serviceIds }` for active staff with working hours and at least one of
  those services. Nothing else about staff or the owner is shown.
- `day`: `{ date, slots: [{ startsAt, startTime, staffIds }] }`. `startsAt` is UTC,
  `startTime` is `HH:MM` where the practice is, `staffIds` is who is free then.

Each user can make 120 requests a minute to `/practices` and `/appointments` paths together; more gives 429
`RATE_LIMITED`.

Search:
- `search` is trimmed, at most 100 characters, and may be missing or empty for all.
- Every word must appear in the name or the address, ignoring capitals. `%`, `_` and
  `\` are ordinary characters.
- At most 50 practices, ordered by name. `hasMore` is true when there are others.

Code:
- Every business gets a permanent code: 6 characters from
  `23456789ABCDEFGHJKMNPQRSTUVWXYZ` (no 0, 1, I, L or O, which look alike).
- Lookup ignores capitals. A malformed or unknown code gives 404.
- It is for sharing, not a secret: every bookable practice is also in the search.

Slots:
- `serviceId` is required and `staffId` is optional; leaving it out means anyone. A
  service or staff member that is not on the practice page, or a staff member who does
  not offer the service, gives 404. A missing or malformed value gives 400.
- `from` is a date, by default today. `days` is 1 to 31, by default 7.
- `today` is the date at the practice. `lastDate`, 90 days later, is the last day that
  can be booked. Every requested day is listed in order; days before `today` or after
  `lastDate` have no slots.
- Working hours that touch, such as 9:00 to 12:00 and 12:00 to 17:00, count as one
  period. Starts are every 15 minutes from the start of a period, and stay on that grid
  after an appointment.
- The whole service must fit in the period without touching time off or an appointment
  that is not cancelled. Ending exactly when the next one starts is fine.
- Only starts later than now. Ordered by `startsAt`; `staffIds` by staff name.
- On days when the clocks change, lengths are real minutes, so a 60-minute service
  always lasts 60 minutes.

## Feature 4: book, reschedule and cancel
Customers only: an owner gets 403 `CUSTOMERS_ONLY`. Customers only ever see their own
appointments; any other ID, or a malformed one, gives 404 `APPOINTMENT_NOT_FOUND`.

| Method and path | Body | Returns |
|---|---|---|
| `GET /appointments` | | 200 `{ upcoming: [appointment], past: [appointment], hasMorePast }` |
| `GET /appointments/:id` | | 200 `{ appointment }` |
| `POST /appointments` | `requestId, practiceId, serviceId, staffId, startsAt, priceCents, currency, durationMin` | 201 `{ appointment }` |
| `GET /appointments/:id/slots?staffId=&from=&days=` | | 200 `{ today, lastDate, days: [day] }` |
| `PUT /appointments/:id` | `staffId, startsAt` | 200 `{ appointment }` |
| `POST /appointments/:id/cancel` | | 200 `{ appointment }` |

`appointment`:

```json
{ "id": "...", "status": "booked", "startsAt": "2027-01-12T04:00:00Z", "endsAt": "2027-01-12T05:00:00Z",
  "date": "2027-01-12", "startTime": "09:00", "durationMin": 60, "priceCents": 500000, "currency": "PKR",
  "changeUntil": "2027-01-11T04:00:00Z", "changeUntilDate": "2027-01-11", "changeUntilTime": "09:00",
  "canChange": true,
  "practice": { "id": "...", "name": "...", "address": "...", "timezone": "Asia/Karachi" },
  "service": { "id": "...", "name": "..." }, "staff": { "id": "...", "name": "..." } }
```

- `status` is `booked`, `completed`, `no_show` or `cancelled`. `date` and `startTime` are
  what the practice's clock shows.
- Price, currency and length are saved when booking, and never change afterwards.
  Names, address and timezone are the current ones.
- `changeUntil` is exactly 24 hours before the start; `changeUntilDate` and
  `changeUntilTime` are that moment on the practice's clock. `canChange` is true when the status
  is `booked` and it is not later than `changeUntil`.

List:
- `upcoming` is `booked` and not ended yet, soonest first. `past` is everything else,
  including cancelled ones, latest start first, at most 50. `hasMorePast` is true when
  there are more.

Book:
- `staffId` is an ID, or `null` for anyone. Then the server picks, among those free at
  that time, the one with the fewest appointments that day at the practice (not counting
  cancelled ones); a tie goes to the first by name.
- `startsAt` must be one of the slots `GET /practices/:id/slots` would give at that
  moment, otherwise 409 `SLOT_TAKEN`. That covers the past, more than 90 days ahead, days
  off, outside working hours and off the 15-minute grid. A badly written time gives 400.
- Something missing from the practice page gives the same 404 codes as in Feature 3.
- `priceCents`, `currency` and `durationMin` are what the customer saw. If the service has other
  values now, 409 `SERVICE_CHANGED`: nobody books at a price they did not see.
- A customer has at most 10 upcoming appointments in all; more gives 409 `LIMIT_REACHED`.
- `requestId` is a UUID the app makes once per booking. If the answer gets lost, sending
  the same one again never books twice: it gives 200 with the appointment as it is now,
  before any other check. (It is not the `requestId` in errors.)
- Checks happen in this order: `requestId` seen before, 404s, `SERVICE_CHANGED`,
  `LIMIT_REACHED`, `SLOT_TAKEN`.
- Booking less than 24 hours ahead is allowed, but then it cannot be changed or
  cancelled in the app.

Reschedule:
- The appointment keeps its ID, service, price and length.
- `GET /appointments/:id/slots` works like the practice's slots, with the saved length,
  and as if this appointment were not there. So it can move by only 15 minutes.
- `staffId` in the body is an ID, or `null` for anyone; `null` keeps the same person if
  they are free. In the query, leaving it out means anyone. Someone who does not offer
  the service (any more) gives 404 `STAFF_NOT_FOUND`; nobody at all, 404 `SERVICE_NOT_FOUND`.
- The limit of 10 does not matter here: moving is not a new booking.
- Checks happen in this order: 404, `booked` and already at that time with that staff member (or
  `staffId` is `null`), which gives 200 and changes nothing, `APPOINTMENT_CLOSED`,
  `TOO_LATE`, `SLOT_TAKEN`. The slots path also gives `APPOINTMENT_CLOSED` and `TOO_LATE`.
- When it fails, the old time stays booked.

Cancel:
- Cancelling one that is already cancelled gives 200. Completed or no-show gives
  `APPOINTMENT_CLOSED`. Less than 24 hours before the start gives `TOO_LATE`.
- The time is free for others at once.

Two people at the same moment: one gets the slot, the other 409 `SLOT_TAKEN`. Booking,
moving, and every owner change to services, staff, hours and days off take turns per
practice, so a booking never uses old information. The database's `no_overlap` rule stays
as the last guard.

## Feature 5: owner calendar
Owners only, under `/business`, so the rules of Feature 2 hold: a customer gets 403, and an
appointment of another practice gives 404 `APPOINTMENT_NOT_FOUND`.

| Method and path | Body | Returns |
|---|---|---|
| `GET /business/appointments?date=` | | 200 `{ today, days: [day] }` |
| `GET /business/appointments/:id` | | 200 `{ appointment }` |
| `GET /business/slots?serviceId=&staffId=&from=&days=` | | 200 `{ today, lastDate, days: [day] }` |
| `POST /business/appointments` | `requestId, serviceId, staffId, startsAt, priceCents, currency, durationMin, guestName, guestPhone` | 201 `{ appointment }` |
| `GET /business/appointments/:id/slots?staffId=&from=&days=` | | 200 `{ today, lastDate, days: [day] }` |
| `PUT /business/appointments/:id` | `staffId, startsAt` | 200 `{ appointment }` |
| `POST /business/appointments/:id/cancel` | | 200 `{ appointment }` |
| `PUT /business/appointments/:id/status` | `status` | 200 `{ appointment }` |

`appointment` here is what the owner sees:

```json
{ "id": "...", "status": "booked", "startsAt": "2027-01-12T04:00:00Z", "endsAt": "2027-01-12T05:00:00Z",
  "date": "2027-01-12", "startTime": "09:00", "endTime": "10:00", "durationMin": 60,
  "priceCents": 500000, "currency": "PKR", "timezone": "Asia/Karachi",
  "hasStarted": false, "hasEnded": false,
  "person": { "name": "...", "email": "...", "phone": null, "isGuest": false, "getsEmails": true }, "notice": null,
  "service": { "id": "...", "name": "..." }, "staff": { "id": "...", "name": "..." } }
```

- `person` is the customer's account name and email, or the guest's name and phone. What is
  not known is `null`.
- `hasStarted` and `hasEnded` are judged by the server's clock.
- `getsEmails` is false for guests, and for customers who have not confirmed their email. The
  owner then has to tell them about changes.
- `notice` is how telling the customer about the owner's last move or cancellation went:
  `waiting`, `sent`, `failed`, or `null` when there is nothing to tell. See Feature 7.

Week:
- `date` is any date from 2000 to 2100, by default today at the practice. The answer has the
  seven days of its week, Monday to Sunday: `{ date, appointments }`.
- An appointment is listed on the day it starts, ordered by start and then staff name.
  Cancelled ones are listed too, and so are those with staff who were removed since.

Walk-in or phone booking:
- `guestName` is 1 to 100 characters. `guestPhone` is `null` or 5 to 30 characters: digits,
  spaces and `+ - ( ) . /`, with at least 5 digits.
- Everything else works as in Feature 4: `requestId`, `staffId`, the free slots, and
  `SERVICE_CHANGED`. There is no limit of 10. Checks happen in this order: `requestId` seen
  before, 404s, `SERVICE_CHANGED`, `SLOT_TAKEN`.
- `requestId` counts per practice.
- `GET /business/slots` is like the practice's slots, but it also has times that began less than
  15 minutes ago, for somebody who is standing at the desk. So does moving.

Move and cancel:
- As in Feature 4, but at any time, also less than 24 hours before the start or after it. So
  `TOO_LATE` never happens here. The status must be `booked`, or it is `APPOINTMENT_CLOSED`.

Completed or no-show:
- `status` is `completed`, `no_show`, or `booked` to undo either of them. The same status
  again gives 200.
- A cancelled one gives `APPOINTMENT_CLOSED`. One that has not started gives `TOO_EARLY`.
- The time stays taken, whatever the status, unless it is cancelled.

Customers get an email when the owner moves or cancels; see Feature 7. Guests have no email
address, so the app asks the owner to contact them.

## Feature 6: stats
Owners only, under `/business`, so the rules of Feature 2 hold.

| Method and path | Returns |
|---|---|
| `GET /business/stats?days=` | 200 `{ today, from, to, bookings, firstNotMarked, hours }` |
| `GET /business/stats?from=&to=` | the same, for chosen dates |

```json
{ "today": "2027-01-28", "from": "2027-01-01", "to": "2027-01-28",
  "bookings": { "total": 40, "completed": 30, "noShow": 4, "notMarked": 5, "upcoming": 1, "cancelled": 6 },
  "firstNotMarked": "2027-01-05",
  "hours": [{ "weekday": 1, "hour": 9, "count": 8 }] }
```

- `days` is 1 to 366, by default 28: that many days, of which the last is today at the
  practice. Four whole weeks have every weekday equally often, so weekdays can be compared.
- `from` and `to` go together, and never with `days`. Both are included. They are from 2000 to
  2100, and at most 366 days. They may be in the future.
- An appointment counts on the day, and in the hour, that it starts on the practice's clock.
  Those with staff or services that were removed since count too.
- `total` leaves out the cancelled ones, and is always `completed + noShow + notMarked +
  upcoming`. `notMarked` is over, but still `booked`; `firstNotMarked` is the date of the
  earliest one, or `null`, so that the app can open that day. `upcoming` is `booked` and not over yet.
- `hours` counts the same appointments as `total`. Weekday 0 is Sunday. Hours with none are
  left out. It is ordered by weekday and then hour.
- The app works out the share of no-shows as `noShow / (completed + noShow)`, because nobody
  knows yet about the others.

## Feature 7: emails
The server sends these by itself, in English. There are no new paths. Only customers who have
confirmed their email get them, never guests or owners. For codes, see Feature 1.

| Email | When |
|---|---|
| Reminder | 24 hours before the start, and again 2 hours before |
| Moved | the owner chose another time or staff member |
| Cancelled | the owner cancelled |

- Reminders are for appointments that are `booked`. There is none if that time was only chosen
  after the moment of the reminder: whoever books for this afternoon gets no reminder at once.
- The same reminder never goes out twice for the same start. After a move, the new time gets
  its own reminders. After trouble, reminders still go out up to 12 hours late (the first) or
  1 hour late (the second).
- Customers are not told about their own changes, nor about a time that has already begun.
- Changes that follow each other before the email is out become one email, which starts from
  what the customer knew. If nothing changed in the end, there is none.
- Saving a change never waits for the mail server. The email is saved with it, and usually
  goes out within 15 seconds. When the mail server has trouble the server tries again after
  1, 2, 4... at most 30 minutes, for 2 days or until the appointment starts.
- `sent` means that the mail server took it. That is no proof that it arrived or was read.
- If the connection breaks while an email is handed over, nobody knows whether it went out.
  A reminder is then not repeated. An email about a change is, because missing it is worse.
- Emails are less private than the app, so they do not name the service. They have the name,
  time, staff member, and the practice's name and address.
- The log has the email's ID and error codes, and never names, addresses or texts.
