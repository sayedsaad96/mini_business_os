import 'package:get_it/get_it.dart';
import '../database/app_database.dart';

final getIt = GetIt.instance;

/// Initializes dependency injection for the entire application.
Future<void> setupInjection({AppDatabase? testDb}) async {
  if (getIt.isRegistered<AppDatabase>()) {
    await getIt.unregister<AppDatabase>();
  }

  // Register local SQLite database
  getIt.registerLazySingleton<AppDatabase>(() => testDb ?? AppDatabase());
}
