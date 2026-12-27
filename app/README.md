# BookEasy app

Flutter app for customers and owners. Working so far: accounts; for
owners the practice, services, staff, weekly hours, days off, practice code and
preview; for customers finding a practice and seeing free times. Booking comes
next.

```sh
flutter run -d chrome --web-port 8080
flutter analyze
flutter test
flutter build web
```

The backend address lives in `lib/config.dart` (default
`http://localhost:3100/api`). To use another one, add
`--dart-define=API_BASE_URL=https://example.com/api`.

- `lib/api`: calls to the backend, matching `docs/api.md`
- `lib/auth`: login logic and saved token
- `lib/browse`: customer logic: search, practice code, free times
- `lib/business`: owner logic, input rules, prices, time zones
- `lib/logic`: shared loading, saving and list logic
- `lib/api/api_error_code.dart`: the error codes of `docs/api.md`
- `lib/error_messages.dart`: the words for every error
- `lib/widgets/form_controller.dart`: sending a form, and errors under its fields
- `lib/screens`, `lib/widgets`: what people see
- `test/support`: a fake API, so tests need no server
