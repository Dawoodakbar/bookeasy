# BookEasy API

Base URL in development: `http://localhost:3100/api`

- JSON with camelCase names. IDs are UUID strings.
- Times are UTC ISO 8601: `2027-01-12T08:00:00Z`. Dates are `YYYY-MM-DD` in the
  business's timezone. Working hours are local `HH:MM`.
- Money is a whole number of the smallest unit: `priceCents`.
- Send `Authorization: Bearer <token>` everywhere except sign up and log in.
- Errors: `{ "error": { "code": "SLOT_TAKEN", "message": "That slot was just taken" } }`

| Status | Meaning |
|---|---|
| 400 | Invalid input (`INVALID_INPUT`) |
| 401 | Not logged in, or wrong login (`UNAUTHORIZED`) |
| 403 | Wrong role (`FORBIDDEN`) |
| 404 | Not found, or belongs to someone else (`NOT_FOUND`) |
| 429 | Too many tries, wait and try again (`RATE_LIMITED`) |
| 500 | Unexpected server problem (`INTERNAL_ERROR`) |
| 409 | `SLOT_TAKEN`, `EMAIL_TAKEN`, `BUSINESS_EXISTS`, or `TOO_LATE` (inside 24 hours) |

## Feature 1: accounts
| Method and path | Body | Returns |
|---|---|---|
| `POST /auth/signup` | `name, email, password, role` | 201 `{ token, user }` |
| `POST /auth/login` | `email, password` | 200 `{ token, user }` |
| `GET /me` | | 200 `{ user }` |

`user` is `{ id, name, email, role }`; `role` is `customer` or `owner`.
Names are 1 to 100 characters, emails at most 254, passwords 8 to 256. Emails are saved
and returned in lowercase. A badly formed email gives 400. Never return the password hash.

## Feature 2: business setup
Owners only: a customer gets 403. An owner has one business, found from the token,
so no business ID is sent. Until it exists, every path under `/business` except
`POST /business` gives 404. An ID that is malformed, archived or belongs to another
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
| `POST /business/staff/:id/time-off` | `startDate, endDate` | 201 `{ daysOff }` |
| `DELETE /business/staff/:id/time-off/:timeOffId` | | 204 |

- `business`: `{ id, name, address, timezone, currency }`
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
- Working hours: `endTime` is after `startTime`. Periods on one day must not overlap,
  but may touch. At most 6 per day. Night shifts past midnight are not supported.
- Days off are whole days, both dates included, at most 366 days. Overlapping
  entries are allowed. The list has only entries that have not ended yet, judged by
  today's date in the business's timezone. An `endDate` before today gives 400.
- DELETE on a service or staff member archives it: it disappears from every list and
  from `serviceIds`, but its history stays.
- Order: services and staff by name, working hours by weekday then start time, days
  off by start date.

## Later features (add full details before building each one)
3. **Browse, customer:** business page and free slots
   `GET /businesses/:id/slots?serviceId=&date=&staffId=` (no `staffId` = anyone)
4. **Book, customer:** create, list, reschedule and cancel appointments
5. **Owner calendar:** day and week view, walk-ins, mark completed or no-show
6. **Stats, owner:** bookings, no-shows, busiest hours
7. **Reminders**
