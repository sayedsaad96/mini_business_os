import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'app/app.dart';
import 'core/di/injection.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();

  await Supabase.initialize(
    url: 'https://ntmihfmuyhhizoyorxpb.supabase.co',
    publishableKey: 'sb_publishable_Cnz9mjbyKyVIhzkqxO0Etw_Ac_mT46M',
  );

  // Initialize service locator and core services
  await setupInjection();

  runApp(const MiniBusinessOSApp());
}
