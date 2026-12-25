# BookEasy

Appointment booking for dentists. One Flutter app with two roles: customer and owner.

- `docs/spec.md`: what we are building and the business rules
- `docs/api.md`: the agreement between app and backend. Change it first, then the code.
- `docs/architecture.md`: how the parts fit together, and why
- `docs/phases.md`: the plan and current status
- `docs/build-log.md`: what was built and how. Add a section after every phase
- `backend/`: Node.js, TypeScript, Express, PostgreSQL
- `app/`: Flutter (created by flutter-dev on its first task)
- `scripts/db.sh start|stop|test|reset`: local development database

## Rules
- Build one feature at a time: API doc, then backend and app, then review.
- Store times in UTC. Show them in the business's timezone, not the phone's.
- The backend enforces every rule. Hiding a button in the app is not enough.
- Never commit `.env`, passwords or keys.
- The user is new to agents and this stack: explain results in simple words.
