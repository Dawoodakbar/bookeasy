import 'package:material_ui/material_ui.dart';

import 'api/api_client.dart';
import 'api/auth_api.dart';
import 'app.dart';
import 'auth/auth_controller.dart';
import 'auth/token_store.dart';
import 'config.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  final client = ApiClient(baseUrl: AppConfig.apiBaseUrl);
  final auth = AuthController(
    api: AuthApi(client),
    tokenStore: const SecureTokenStore(),
  );
  runApp(BookEasyApp(auth: auth, client: client));
}
