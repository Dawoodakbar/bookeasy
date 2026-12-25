/// The one place that holds the backend address.
///
/// Override it when running or building:
/// `--dart-define=API_BASE_URL=https://example.com/api`
abstract final class AppConfig {
  static const apiBaseUrl = String.fromEnvironment(
    'API_BASE_URL',
    defaultValue: 'http://localhost:3100/api',
  );
}
