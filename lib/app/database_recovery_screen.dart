import 'package:material_ui/material_ui.dart';

import '../core/database/migrations/database_migration_exception.dart';
import '../core/design/app_colors.dart';
import '../core/design/app_icons.dart';
import '../core/design/app_tone.dart';
import '../core/design/design_tokens.dart';
import '../core/ui/app_card.dart';
import 'app_strings.dart';

/// Full-screen fallback shown when a database migration fails: explains the
/// failure, exposes the technical error and where the safety copy lives.
class DatabaseRecoveryScreen extends StatelessWidget {
  const DatabaseRecoveryScreen({super.key, required this.failure});

  final DatabaseMigrationException failure;

  @override
  Widget build(BuildContext context) {
    final semantic = AppSemanticColors.of(context);
    final (danger, dangerContainer) = AppTone.danger.resolveColors(context);
    final (warning, warningContainer) = AppTone.warning.resolveColors(context);
    final backupPath = failure.backupPath;

    return Scaffold(
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 560),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Center(
                    child: Container(
                      width: 76,
                      height: 76,
                      decoration: BoxDecoration(
                        color: dangerContainer,
                        borderRadius: BorderRadius.circular(AppRadius.xl),
                      ),
                      child: Icon(
                        AppIcons.database,
                        size: 38,
                        color: danger,
                      ),
                    ),
                  ),
                  const SizedBox(height: AppSpacing.lg),
                  Text(
                    context.tr(
                      'تعذّر ترقية قاعدة البيانات',
                      'Database upgrade failed',
                    ),
                    style: TextStyle(
                      fontSize: 20,
                      fontWeight: FontWeight.w800,
                      color: semantic.textPrimary,
                    ),
                  ),
                  const SizedBox(height: AppSpacing.sm),
                  Text(
                    context.tr(
                      'احتفظ بملف قاعدة البيانات وراجع تفاصيل الخطأ قبل إعادة تشغيل التطبيق.',
                      'Keep the database file and review the error details before restarting the app.',
                    ),
                    style: TextStyle(
                      fontSize: 14,
                      color: semantic.textSecondary,
                      height: 1.6,
                    ),
                  ),
                  const SizedBox(height: AppSpacing.lg),
                  AppCard(
                    borderColor: danger.withValues(alpha: 0.35),
                    child: SelectableText(
                      failure.message,
                      textDirection: TextDirection.ltr,
                      style: TextStyle(
                        fontSize: 13,
                        height: 1.6,
                        color: semantic.textPrimary,
                      ),
                    ),
                  ),
                  if (backupPath != null) ...[
                    const SizedBox(height: AppSpacing.lg),
                    AppCard(
                      background: warningContainer,
                      borderColor: warning.withValues(alpha: 0.35),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Icon(AppIcons.warning, size: 18, color: warning),
                              const SizedBox(width: 8),
                              Text(
                                context.tr(
                                  'مسار نسخة الأمان',
                                  'Safety backup path',
                                ),
                                style: TextStyle(
                                  fontSize: 13,
                                  fontWeight: FontWeight.w700,
                                  color: semantic.textPrimary,
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: AppSpacing.sm),
                          SelectableText(
                            backupPath,
                            textDirection: TextDirection.ltr,
                            style: TextStyle(
                              fontSize: 12.5,
                              height: 1.5,
                              color: semantic.textSecondary,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
