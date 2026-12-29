# BookEasy

Appointment booking for dentists. One Flutter app for customers and practice owners,
with a Node.js and PostgreSQL backend.

<table>
  <tr>
    <td align="center" width="25%"><img src="docs/screenshots/iphone/customer-home.png" alt="Find a dentist" width="200"><br>Find a dentist</td>
    <td align="center" width="25%"><img src="docs/screenshots/iphone/times.png" alt="Choose a time" width="200"><br>Choose a time</td>
    <td align="center" width="25%"><img src="docs/screenshots/iphone/calendar-day.png" alt="Owner calendar" width="200"><br>Owner calendar</td>
    <td align="center" width="25%"><img src="docs/screenshots/iphone/stats.png" alt="Stats" width="200"><br>Stats</td>
  </tr>
</table>

## What it does

**Customers** find a dentist by name, address or code, see the free times, and book, move or
cancel an appointment. They get reminders by email.

**Practice owners** set up services, staff, weekly hours and days off. They see all appointments
in a calendar, add people who call or walk in, and see stats such as no-shows and busiest hours.

**Good to know**
- Two people can never book the same time, even when they tap at the same moment
- Times are always shown on the practice's clock, wherever the phone is
- iPhones with iOS 26 or newer show Apple's real Liquid Glass. Other devices get the same look
  without glass

It is not online yet: for now it runs on your own computer. See [the plan](docs/phases.md).

## Screenshots

All names and practices are made up.

### iPhone

Taken on an iPhone 18 Pro simulator. Four more are at the top of this page.

<details>
<summary><b>Accounts</b></summary>

<table>
  <tr>
    <td align="center" width="25%"><img src="docs/screenshots/iphone/login.png" alt="Log in" width="200"><br>Log in</td>
    <td align="center" width="25%"><img src="docs/screenshots/iphone/signup.png" alt="Create an account" width="200"><br>Create an account</td>
    <td align="center" width="25%"><img src="docs/screenshots/iphone/forgot.png" alt="Forgot password" width="200"><br>Forgot password</td>
    <td align="center" width="25%"><img src="docs/screenshots/iphone/account.png" alt="Your account" width="200"><br>Your account</td>
  </tr>
  <tr>
    <td align="center" width="25%"><img src="docs/screenshots/iphone/delete-account.png" alt="Delete account" width="200"><br>Delete account</td>
  </tr>
</table>

</details>

<details>
<summary><b>Customer</b></summary>

<table>
  <tr>
    <td align="center" width="25%"><img src="docs/screenshots/iphone/code.png" alt="Enter a practice code" width="200"><br>Enter a practice code</td>
    <td align="center" width="25%"><img src="docs/screenshots/iphone/practice.png" alt="Choose a service" width="200"><br>Choose a service</td>
    <td align="center" width="25%"><img src="docs/screenshots/iphone/choose-staff.png" alt="Choose who" width="200"><br>Choose who</td>
    <td align="center" width="25%"><img src="docs/screenshots/iphone/check-and-book.png" alt="Check and book" width="200"><br>Check and book</td>
  </tr>
  <tr>
    <td align="center" width="25%"><img src="docs/screenshots/iphone/booked.png" alt="Booked" width="200"><br>Booked</td>
    <td align="center" width="25%"><img src="docs/screenshots/iphone/my-appointments.png" alt="My appointments" width="200"><br>My appointments</td>
    <td align="center" width="25%"><img src="docs/screenshots/iphone/appointment.png" alt="Appointment" width="200"><br>Appointment</td>
    <td align="center" width="25%"><img src="docs/screenshots/iphone/reschedule.png" alt="Reschedule" width="200"><br>Reschedule</td>
  </tr>
  <tr>
    <td align="center" width="25%"><img src="docs/screenshots/iphone/cancel.png" alt="Cancel" width="200"><br>Cancel</td>
  </tr>
</table>

</details>

<details>
<summary><b>Practice owner</b></summary>

<table>
  <tr>
    <td align="center" width="25%"><img src="docs/screenshots/iphone/set-up-practice.png" alt="Set up a practice" width="200"><br>Set up a practice</td>
    <td align="center" width="25%"><img src="docs/screenshots/iphone/calendar-week.png" alt="Week" width="200"><br>Week</td>
    <td align="center" width="25%"><img src="docs/screenshots/iphone/add-booking.png" alt="Add a booking" width="200"><br>Add a booking</td>
    <td align="center" width="25%"><img src="docs/screenshots/iphone/owner-appointment.png" alt="Appointment" width="200"><br>Appointment</td>
  </tr>
  <tr>
    <td align="center" width="25%"><img src="docs/screenshots/iphone/services.png" alt="Services" width="200"><br>Services</td>
    <td align="center" width="25%"><img src="docs/screenshots/iphone/edit-service.png" alt="Edit a service" width="200"><br>Edit a service</td>
    <td align="center" width="25%"><img src="docs/screenshots/iphone/staff.png" alt="Staff" width="200"><br>Staff</td>
    <td align="center" width="25%"><img src="docs/screenshots/iphone/staff-member.png" alt="Staff member" width="200"><br>Staff member</td>
  </tr>
  <tr>
    <td align="center" width="25%"><img src="docs/screenshots/iphone/edit-staff.png" alt="Edit staff" width="200"><br>Edit staff</td>
    <td align="center" width="25%"><img src="docs/screenshots/iphone/weekly-hours.png" alt="Weekly hours" width="200"><br>Weekly hours</td>
    <td align="center" width="25%"><img src="docs/screenshots/iphone/days-off.png" alt="Days off" width="200"><br>Days off</td>
    <td align="center" width="25%"><img src="docs/screenshots/iphone/practice-settings.png" alt="Practice" width="200"><br>Practice</td>
  </tr>
</table>

</details>

### Android

Taken on an Android 16 emulator (Pixel 9).

<details>
<summary><b>Accounts</b></summary>

<table>
  <tr>
    <td align="center" width="25%"><img src="docs/screenshots/android/login.png" alt="Log in on Android" width="200"><br>Log in</td>
    <td align="center" width="25%"><img src="docs/screenshots/android/signup.png" alt="Create an account on Android" width="200"><br>Create an account</td>
    <td align="center" width="25%"><img src="docs/screenshots/android/forgot.png" alt="Forgot password on Android" width="200"><br>Forgot password</td>
    <td align="center" width="25%"><img src="docs/screenshots/android/account.png" alt="Your account on Android" width="200"><br>Your account</td>
  </tr>
  <tr>
    <td align="center" width="25%"><img src="docs/screenshots/android/delete-account.png" alt="Delete account on Android" width="200"><br>Delete account</td>
  </tr>
</table>

</details>

<details>
<summary><b>Customer</b></summary>

<table>
  <tr>
    <td align="center" width="25%"><img src="docs/screenshots/android/customer-home.png" alt="Find a dentist on Android" width="200"><br>Find a dentist</td>
    <td align="center" width="25%"><img src="docs/screenshots/android/code.png" alt="Enter a practice code on Android" width="200"><br>Enter a practice code</td>
    <td align="center" width="25%"><img src="docs/screenshots/android/practice.png" alt="Choose a service on Android" width="200"><br>Choose a service</td>
    <td align="center" width="25%"><img src="docs/screenshots/android/choose-staff.png" alt="Choose who on Android" width="200"><br>Choose who</td>
  </tr>
  <tr>
    <td align="center" width="25%"><img src="docs/screenshots/android/times.png" alt="Choose a time on Android" width="200"><br>Choose a time</td>
    <td align="center" width="25%"><img src="docs/screenshots/android/check-and-book.png" alt="Check and book on Android" width="200"><br>Check and book</td>
    <td align="center" width="25%"><img src="docs/screenshots/android/booked.png" alt="Booked on Android" width="200"><br>Booked</td>
    <td align="center" width="25%"><img src="docs/screenshots/android/my-appointments.png" alt="My appointments on Android" width="200"><br>My appointments</td>
  </tr>
  <tr>
    <td align="center" width="25%"><img src="docs/screenshots/android/appointment.png" alt="Appointment on Android" width="200"><br>Appointment</td>
    <td align="center" width="25%"><img src="docs/screenshots/android/reschedule.png" alt="Reschedule on Android" width="200"><br>Reschedule</td>
    <td align="center" width="25%"><img src="docs/screenshots/android/cancel.png" alt="Cancel on Android" width="200"><br>Cancel</td>
  </tr>
</table>

</details>

<details>
<summary><b>Practice owner</b></summary>

<table>
  <tr>
    <td align="center" width="25%"><img src="docs/screenshots/android/set-up-practice.png" alt="Set up a practice on Android" width="200"><br>Set up a practice</td>
    <td align="center" width="25%"><img src="docs/screenshots/android/calendar-day.png" alt="Calendar on Android" width="200"><br>Calendar</td>
    <td align="center" width="25%"><img src="docs/screenshots/android/calendar-week.png" alt="Week on Android" width="200"><br>Week</td>
    <td align="center" width="25%"><img src="docs/screenshots/android/add-booking.png" alt="Add a booking on Android" width="200"><br>Add a booking</td>
  </tr>
  <tr>
    <td align="center" width="25%"><img src="docs/screenshots/android/owner-appointment.png" alt="Appointment on Android" width="200"><br>Appointment</td>
    <td align="center" width="25%"><img src="docs/screenshots/android/stats.png" alt="Stats on Android" width="200"><br>Stats</td>
    <td align="center" width="25%"><img src="docs/screenshots/android/services.png" alt="Services on Android" width="200"><br>Services</td>
    <td align="center" width="25%"><img src="docs/screenshots/android/edit-service.png" alt="Edit a service on Android" width="200"><br>Edit a service</td>
  </tr>
  <tr>
    <td align="center" width="25%"><img src="docs/screenshots/android/staff.png" alt="Staff on Android" width="200"><br>Staff</td>
    <td align="center" width="25%"><img src="docs/screenshots/android/staff-member.png" alt="Staff member on Android" width="200"><br>Staff member</td>
    <td align="center" width="25%"><img src="docs/screenshots/android/edit-staff.png" alt="Edit staff on Android" width="200"><br>Edit staff</td>
    <td align="center" width="25%"><img src="docs/screenshots/android/weekly-hours.png" alt="Weekly hours on Android" width="200"><br>Weekly hours</td>
  </tr>
  <tr>
    <td align="center" width="25%"><img src="docs/screenshots/android/days-off.png" alt="Days off on Android" width="200"><br>Days off</td>
    <td align="center" width="25%"><img src="docs/screenshots/android/practice-settings.png" alt="Practice on Android" width="200"><br>Practice</td>
  </tr>
</table>

</details>

## Built with

| Part | Made with |
|---|---|
| App | Flutter, one app for customers and owners |
| Server | Node.js, TypeScript, Express |
| Database | PostgreSQL |

## Run it

You need Node.js 24, Flutter 3.50 and PostgreSQL 18. `scripts/db.sh` expects
PostgreSQL from Homebrew; set `PG_BIN` if yours is somewhere else.

First time:

```bash
cd backend
npm install
cp .env.example .env    # then set JWT_SECRET, as explained in the file
npm run build
cd ../app
flutter build web
cd ..
```

Every time, from the project folder:

```bash
scripts/start.sh
```

Then open http://localhost:8080 and create an account; there are no ready-made ones.
Keep the terminal open. Ctrl+C stops the backend and the app.

To see it on an iPhone simulator (you need Xcode), open the simulator, leave the terminal above
running, and type this in a second one:

```bash
cd app
flutter run
```

To see it on an Android emulator (you need Android Studio, or only its command-line tools), open
the emulator and type this in the second terminal. The first line lets the emulator reach the
backend on your computer:

```bash
adb reverse tcp:3100 tcp:3100
cd app
flutter run
```

## Emails

On your computer no email is really sent. Each one becomes a file in `backend/outbox/` that you
can open in a mail program. That is also where you find the codes for confirming an email address
or choosing a new password. To send real ones, set `SMTP_URL` and `MAIL_FROM`, as explained in
`backend/.env.example`.

## Tests

```bash
cd backend && npm test
cd app && flutter test
```

The backend tests need the database running.

## Documents

- [Architecture](docs/architecture.md)
- [Phases](docs/phases.md)
- [Build log](docs/build-log.md): what was built, and how
- [API](docs/api.md)
- [Product spec](docs/spec.md)
