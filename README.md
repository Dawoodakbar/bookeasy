# BookEasy

Appointment booking for dentists. One Flutter app for customers and practice owners,
with a Node.js and PostgreSQL backend.

**Working so far:** accounts, and setting up a practice. See [the plan](docs/phases.md).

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

Backend, in one terminal:

```bash
scripts/db.sh start && cd backend && npm start
```

App, in a second terminal, then open http://localhost:8080:

```bash
python3 scripts/serve_app.py
```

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
