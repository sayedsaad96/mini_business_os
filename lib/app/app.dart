import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import '../core/di/injection.dart';
import '../features/auth/presentation/cubit/staff_auth_cubit.dart';
import 'app_router.dart';
import 'app_theme.dart';

class MiniBusinessOSApp extends StatelessWidget {
  final RouterConfig<Object>? router;
  const MiniBusinessOSApp({super.key, this.router});

  @override
  Widget build(BuildContext context) {
    final app = MaterialApp.router(
      title: 'Mini Business OS',
      locale: const Locale('ar'),
      supportedLocales: const [Locale('ar')],
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      debugShowCheckedModeBanner: false,
      theme: AppTheme.lightTheme,
      darkTheme: AppTheme.darkTheme,
      themeMode: ThemeMode.light,
      routerConfig: router ?? appRouter,
    );

    if (getIt.isRegistered<StaffAuthCubit>()) {
      return BlocProvider<StaffAuthCubit>.value(
        value: getIt<StaffAuthCubit>(),
        child: app,
      );
    }

    return app;
  }
}
