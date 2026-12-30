import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/config/activation_mode.dart';
import '../../core/database/migrations/database_migration_exception.dart';
import '../../core/design/app_colors.dart';
import '../../core/design/app_icons.dart';
import '../../core/design/design_tokens.dart';
import '../../core/di/injection.dart';
import '../../features/activation/domain/repositories/activation_repository.dart';
import '../app_strings.dart';
import '../app_theme.dart';
import '../database_recovery_screen.dart';

/// Splash / bootstrap screen that determines the activation state.
class SplashScreen extends StatefulWidget {
  const SplashScreen({super.key});

  @override
  State<SplashScreen> createState() => _SplashScreenState();
}

class _SplashScreenState extends State<SplashScreen> {
  DatabaseMigrationException? _migrationFailure;

  @override
  void initState() {
    super.initState();
    _checkInitialState();
  }

  Future<void> _checkInitialState() async {
    final minDelay = Future<void>.delayed(const Duration(milliseconds: 300));
    try {
      final repo = getIt<ActivationRepository>();
      final isAuthorized = buildActivationMode.allowsDemo
          ? await repo.isDeviceActivated()
          : await repo.isSessionAuthorized();
      final isOwnerOnly = isAuthorized ? await repo.isOwnerOnlyDevice() : false;
      await minDelay;
      if (!mounted) return;
      if (isAuthorized) {
        context.go(isOwnerOnly ? '/owner' : '/home');
      } else {
        context.go('/activation');
      }
    } on DatabaseMigrationException catch (error) {
      await minDelay;
      if (mounted) setState(() => _migrationFailure = error);
    } catch (_) {
      await minDelay;
      if (mounted) context.go('/activation');
    }
  }

  @override
  Widget build(BuildContext context) {
    final failure = _migrationFailure;
    if (failure != null) return DatabaseRecoveryScreen(failure: failure);

    final semantic = AppSemanticColors.of(context);
    final dark = Theme.of(context).brightness == Brightness.dark;
    final accent = dark ? AppTheme.emeraldDark : AppTheme.emeraldAction;

    return Scaffold(
      body: Center(
        child: Padding(
          padding: const EdgeInsets.all(AppSpacing.xl),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              // Brand squircle emblem with refined emerald gradient & soft halo.
              TweenAnimationBuilder<double>(
                tween: Tween(begin: 0.0, end: 1.0),
                duration: AppDurations.slow,
                curve: AppCurves.emphasized,
                builder: (context, t, child) {
                  return Opacity(
                    opacity: t,
                    child: Transform.scale(scale: 0.92 + 0.08 * t, child: child),
                  );
                },
                child: Container(
                  width: 88,
                  height: 88,
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: AlignmentDirectional.topStart,
                      end: AlignmentDirectional.bottomEnd,
                      colors: dark
                          ? const [Color(0xFF2DD4A0), Color(0xFF0A7A5A)]
                          : const [Color(0xFF0A7A5A), Color(0xFF065F46)],
                    ),
                    borderRadius: BorderRadius.circular(AppRadius.xxl),
                    boxShadow: [
                      BoxShadow(
                        color: accent.withValues(alpha: dark ? 0.28 : 0.22),
                        blurRadius: 32,
                        offset: const Offset(0, 12),
                      ),
                    ],
                  ),
                  child: Icon(
                    AppIcons.store,
                    size: 42,
                    color: dark ? const Color(0xFF052E22) : Colors.white,
                  ),
                ),
              ),
              const SizedBox(height: AppSpacing.xl),
              Text(
                'Mini Business OS',
                style: TextStyle(
                  fontSize: 24,
                  fontWeight: FontWeight.w800,
                  color: semantic.textPrimary,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                context.tr(
                  'نظام التشغيل التجاري الخفيف',
                  'Lightweight Business Operating System',
                ),
                style: TextStyle(
                  fontSize: 13.5,
                  fontWeight: FontWeight.w500,
                  color: semantic.textSecondary,
                ),
              ),
              const SizedBox(height: AppSpacing.xxl),
              SizedBox(
                width: 120,
                height: 3,
                child: ClipRRect(
                  borderRadius: AppRadius.pill,
                  child: LinearProgressIndicator(
                    color: accent,
                    backgroundColor: semantic.innerTile,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
