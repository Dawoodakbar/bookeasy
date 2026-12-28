# BookEasy

Appointment booking for dentists. One Flutter app for customers and practice owners,
with a Node.js and PostgreSQL backend.

**Working so far:** accounts (with email confirmation, password reset and deletion), setting up a practice, finding a dentist, booking, rescheduling and cancelling, the owner's calendar with walk-in bookings, stats, and email reminders. See [the plan](docs/phases.md).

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
