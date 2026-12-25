# BookEasy app

Flutter app for customers and owners. Working so far: accounts, and for
owners the practice, services, staff, weekly hours and days off.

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
- `lib/business`: owner logic, input rules, prices, time zones
- `lib/logic`: shared loading, saving and list logic
- `lib/error_messages.dart`: every error message
- `lib/screens`, `lib/widgets`: what people see
- `test/support`: a fake API, so tests need no server
