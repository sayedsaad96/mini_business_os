import 'package:get_it/get_it.dart';
import '../database/app_database.dart';
import '../../features/activation/data/repositories/activation_repository_impl.dart';
import '../../features/activation/domain/repositories/activation_repository.dart';
import '../../features/activation/presentation/cubit/activation_cubit.dart';

final getIt = GetIt.instance;

/// Initializes dependency injection for the entire application.
Future<void> setupInjection({AppDatabase? testDb}) async {
  if (getIt.isRegistered<ActivationCubit>()) {
    await getIt.unregister<ActivationCubit>();
  }
  if (getIt.isRegistered<ActivationRepository>()) {
    await getIt.unregister<ActivationRepository>();
  }
  if (getIt.isRegistered<AppDatabase>()) {
    await getIt.unregister<AppDatabase>();
  }

  // Register local SQLite database
  getIt.registerLazySingleton<AppDatabase>(() => testDb ?? AppDatabase());

  // Feature: Activation
  getIt.registerLazySingleton<ActivationRepository>(
    () => ActivationRepositoryImpl(getIt<AppDatabase>()),
  );
  getIt.registerFactory<ActivationCubit>(
    () => ActivationCubit(getIt<ActivationRepository>()),
  );
}
