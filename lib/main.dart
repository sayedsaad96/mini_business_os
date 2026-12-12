import 'package:material_ui/material_ui.dart';
import 'app/app.dart';
import 'core/di/injection.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();

  // Cloud auth is only initialized by the owner build once the owner pairing
  // path (B2) is wired; merchant builds talk to the gateway exclusively and
  // must not carry a Supabase URL or key in source.

  // Initialize service locator and core services
  await setupInjection();

  runApp(const MiniBusinessOSApp());
}
