import 'package:flutter/material.dart';
import 'app_router.dart';
import 'app_theme.dart';

class MiniBusinessOSApp extends StatelessWidget {
  final RouterConfig<Object>? router;
  const MiniBusinessOSApp({super.key, this.router});

  @override
  Widget build(BuildContext context) {
    return MaterialApp.router(
      title: 'Mini Business OS',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.lightTheme,
      darkTheme: AppTheme.darkTheme,
      themeMode: ThemeMode.light,
      routerConfig: router ?? appRouter,
    );
  }
}
