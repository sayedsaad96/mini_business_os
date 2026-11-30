import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:material_ui/material_ui.dart';
import '../core/di/injection.dart';
import '../features/auth/presentation/cubit/staff_auth_cubit.dart';
import 'app_router.dart';
import 'app_theme.dart';
import 'theme_cubit.dart';

class MiniBusinessOSApp extends StatelessWidget {
  final RouterConfig<Object>? router;
  const MiniBusinessOSApp({super.key, this.router});

  @override
  Widget build(BuildContext context) {
    MaterialApp app(ThemeMode mode) => MaterialApp.router(
          title: 'Mini Business OS',
          locale: const Locale('ar'),
          supportedLocales: const [Locale('ar')],
          localizationsDelegates: GlobalMaterialLocalizations.delegates,
          debugShowCheckedModeBanner: false,
          theme: AppTheme.lightTheme,
          darkTheme: AppTheme.darkTheme,
          themeMode: mode,
          routerConfig: router ?? appRouter,
        );

    Widget content = getIt.isRegistered<ThemeCubit>()
        ? BlocBuilder<ThemeCubit, ThemeMode>(
            builder: (context, mode) => app(mode),
          )
        : app(ThemeMode.light);

    if (getIt.isRegistered<ThemeCubit>()) {
      content = BlocProvider<ThemeCubit>.value(
        value: getIt<ThemeCubit>(),
        child: content,
      );
    }
    if (getIt.isRegistered<StaffAuthCubit>()) {
      content = BlocProvider<StaffAuthCubit>.value(
        value: getIt<StaffAuthCubit>(),
        child: content,
      );
    }
    return content;
  }
}
