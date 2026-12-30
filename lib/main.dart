import 'dart:async';
import 'dart:ui' show PlatformDispatcher;

import 'package:material_ui/material_ui.dart';
import 'app/app.dart';
import 'core/database/connection/connection.dart' as db_connection;
import 'core/di/injection.dart';
import 'features/sync/domain/services/operator_control_service.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await db_connection.closeStaleConnections();

  // Cloud auth is only initialized by the owner build once the owner pairing
  // path (B2) is wired; merchant builds talk to the gateway exclusively and
  // must not carry a Supabase URL or key in source.

  // Initialize service locator and core services
  await setupInjection();

  // Uncaught errors still reach the console as before; on a device paired
  // with a server they also reach the operator, scrubbed of personal data.
  // Resolved lazily inside the callbacks so startup does not open the
  // database before the first frame.
  if (getIt.isRegistered<OperatorControlService>()) {
    FlutterError.onError = (details) {
      FlutterError.presentError(details);
      unawaited(
        getIt<OperatorControlService>().reportError(
          details.exception,
          details.stack ?? StackTrace.empty,
          severity: 'high',
        ),
      );
    };
    PlatformDispatcher.instance.onError = (error, stack) {
      unawaited(
        getIt<OperatorControlService>().reportError(
          error,
          stack,
          severity: 'high',
        ),
      );
      return false;
    };
  }

  runApp(const MiniBusinessOSApp());
}
