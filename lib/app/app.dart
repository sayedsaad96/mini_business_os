import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:material_ui/material_ui.dart';
import '../core/di/injection.dart';
import '../core/config/activation_mode.dart';
import '../features/activation/data/services/commercial_client.dart';
import '../features/activation/presentation/widgets/subscription_monitor.dart';
import '../features/auth/presentation/cubit/staff_auth_cubit.dart';
import 'app_router.dart';
import 'app_strings.dart';
import 'app_theme.dart';
import 'locale_cubit.dart';
import 'theme_cubit.dart';

class MiniBusinessOSApp extends StatelessWidget {
  final RouterConfig<Object>? router;
  const MiniBusinessOSApp({super.key, this.router});

  @override
  Widget build(BuildContext context) {
    Widget app(ThemeMode mode, Locale locale) => AppLocaleScope(
          locale: locale,
          child: MaterialApp.router(
            title: 'Mini Business OS',
            locale: locale,
            supportedLocales: const [Locale('ar'), Locale('en')],
            localizationsDelegates: GlobalMaterialLocalizations.delegates,
            debugShowCheckedModeBanner: false,
            theme: AppTheme.lightTheme,
            darkTheme: AppTheme.darkTheme,
            themeMode: mode,
            routerConfig: router ?? appRouter,
          ),
        );

    Widget buildWithLocale(ThemeMode mode) =>
        getIt.isRegistered<LocaleCubit>()
            ? BlocBuilder<LocaleCubit, Locale>(
                builder: (context, locale) => app(mode, locale),
              )
            : app(mode, const Locale('ar'));

    Widget content = getIt.isRegistered<ThemeCubit>()
        ? BlocBuilder<ThemeCubit, ThemeMode>(
            builder: (context, mode) => buildWithLocale(mode),
          )
        : buildWithLocale(ThemeMode.light);

    if (getIt.isRegistered<ThemeCubit>()) {
      content = BlocProvider<ThemeCubit>.value(
        value: getIt<ThemeCubit>(),
        child: content,
      );
    }
    if (getIt.isRegistered<LocaleCubit>()) {
      content = BlocProvider<LocaleCubit>.value(
        value: getIt<LocaleCubit>(),
        child: content,
      );
    }
    if (getIt.isRegistered<StaffAuthCubit>()) {
      content = BlocProvider<StaffAuthCubit>.value(
        value: getIt<StaffAuthCubit>(),
        child: content,
      );
    }
    if (!buildActivationMode.allowsDemo && getIt.isRegistered<CommercialClient>()) {
      return SubscriptionMonitor(child:content);
    }
    return content;
  }
}
