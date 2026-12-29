# BookEasy architecture

How the whole system fits together, in simple words. For the plan, see
[phases.md](phases.md). For what is already built, see [build-log.md](build-log.md).

## 1. The big picture

```text
   Customer                     Owner
      |                           |
      +------------+--------------+
                   |
          Flutter app (app/)              what people see and tap
          one app, two roles
                   |
                   |  JSON over HTTP, with a login token
                   |  agreement: docs/api.md
                   v
          Node.js API (backend/)          checks every rule
                   |
                   |  SQL
                   v
          PostgreSQL database             keeps the data, blocks double bookings
                   ^
                   |
          Email job (in the backend)      reminders, and news about changes
                   |
                   v
          Mail server                     delivers the emails
```

The app never talks to the database. Everything goes through the API, because an
app on someone's phone can be changed by that person, and a server cannot.

## 2. Who uses it

| User | Has an account? | Can do | Cannot do |
|---|---|---|---|
| Customer | Yes | See dentists, book, reschedule, cancel own appointments | See other customers or owner screens |
| Owner | Yes | Manage one practice: services, staff, hours, calendar, stats | See another practice's data |
| Staff member | No, in version 1 | Appears in the owner's lists and can be booked | Log in |
| Walk-in guest | No | Is added by the owner with a name and optional phone | Log in |

Possible later roles: staff login, receptionist, and a BookEasy administrator.

## 3. How many users can it handle?

Many businesses and customers share one database. Every practice's data is
separated by its business ID, so adding a practice does not need new servers.

We have **not** done a load test, so there is no honest number yet. The design
grows in this order, and each step is only worth doing when it is needed:

1. One API server and one database. This is the right start.
2. A bigger database server, and indexes for slow queries.
3. Several API servers behind a load balancer. Login tokens already allow this,
   but the login rate limit must first move from memory to shared storage.
4. Read copies of the database for calendars and stats.

A load test is part of Phase 8.

## 4. Inside the backend

```text
request -> CORS -> rate limit (login only) -> read JSON
        -> who are you? (token)      401 if unknown
        -> right role?               403 if not
        -> is the input valid?       400 if not
        -> is it your data?          404 if not
        -> SQL
        -> JSON answer, or one shared error format
```

- One file per feature, such as `auth.ts`.
- `errors.ts` turns every failure into the same JSON shape.
- Database changes are numbered files in `backend/db/migrations/`.

## 5. Inside the app

```text
screens/  and widgets/    what is shown
auth/ and feature logic   what state we are in, what happens next
api/                      sends requests, reads answers
models/                   checked data, such as User
```

Each layer only knows the one below it. Screens never build web requests.

**The look** has two parts:

- `theme.dart` has the colours, shapes and letters, for every platform.
- `widgets/glass.dart` decides where iOS draws Liquid Glass. Screens use its widgets, such as
  `MainButton`, and `AppPage` and `AppDialog` next to it. They never use the add-on themselves.

Glass is only for things you tap or that float: the menu, buttons at the top, main buttons and
pop-ups. Lists, cards and forms are not glass, because they have to be easy to read.

## 6. The data

```text
users 1---1 businesses 1---many staff many---many services
                                  |
                                  +-- working_hours   (every week)
                                  +-- time_off        (days off)
                                  +-- appointments    (also link a service, and a
                                                       customer or a guest name)
```

- Removed staff and services are archived, not deleted, so old appointments
  still make sense.
- Appointments are stored in UTC. Working hours and days off are stored in the
  practice's local time, because "9 to 5" means local time.

## 7. Decisions and why

| Decision | Why | Cost |
|---|---|---|
| One app for both roles | One codebase to build and learn | The API must check roles strictly |
| PostgreSQL | It can refuse overlapping bookings by itself | Must be installed and backed up |
| Database makes the final decision on bookings | Two people can tap at the same moment | The API must translate the error |
| Login token, valid 7 days, with a number that must match the account | Simple, works with several servers, and raising the number logs out all devices | Logging out on one device only forgets the token there |
| Codes in emails, not links | The app needs no website address to open | People have to type 8 digits |
| Deleted accounts are emptied, not removed | The other side keeps correct history and stats | Every query must expect a customer without an email |
| Archive instead of delete | Keeps history and stats correct | Every list must leave out archived items |
| Emails wait in a table first | A mail server that is off never stops a booking, and no email is lost or sent twice | They go out a few seconds later |
| The email job runs inside the API server | Nothing extra to start or watch; several servers share the work | A very busy server would want it separate |
| Real glass from iOS, not an imitation | Looks and moves exactly as in Apple's own apps | Needs an add-on (`cupertino_native_better`) and iOS 26. Other devices get the same look without glass |
| With VoiceOver on, buttons inside pages are not glass | VoiceOver cannot find glass buttons by touch above a list | Two versions of each button to keep working |
| Plain SQL, no ORM | Easy to see what happens | More typing |

## 8. Safety

- Passwords are stored as Argon2id hashes, never as text. Codes from emails are not stored.
- Every request checks both the role and who owns the data.
- Someone else's data gives 404, so IDs reveal nothing.
- Dental appointments can count as health information. Before real patients use
  BookEasy, get advice on the privacy law where it will be used (Phase 8).
