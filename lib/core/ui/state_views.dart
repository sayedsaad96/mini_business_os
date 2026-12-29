import 'package:material_ui/material_ui.dart';

import '../../app/app_strings.dart';
import '../design/app_colors.dart';
import '../design/app_icons.dart';
import '../design/app_tone.dart';
import '../design/design_tokens.dart';

/// Shared empty-state: tinted icon circle, title, hint and optional CTA.
class EmptyStateView extends StatelessWidget {
  final String title;
  final String? hint;
  final IconData icon;
  final AppTone tone;
  final Widget? action;

  const EmptyStateView({
    super.key,
    required this.title,
    this.hint,
    this.icon = AppIcons.inbox,
    this.tone = AppTone.neutral,
    this.action,
  });

  @override
  Widget build(BuildContext context) {
    final semantic = AppSemanticColors.of(context);
    final (accent, container) = tone.resolveColors(context);

    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(AppSpacing.xl),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 340),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Container(
                width: 84,
                height: 84,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: container.withValues(alpha: 0.55),
                  shape: BoxShape.circle,
                ),
                child: Container(
                  width: 64,
                  height: 64,
                  decoration: BoxDecoration(
                    color: container,
                    shape: BoxShape.circle,
                    border: Border.all(color: accent.withValues(alpha: 0.14)),
                  ),
                  child: Icon(icon, size: 30, color: accent),
                ),
              ),
              const SizedBox(height: AppSpacing.lg),
              Text(
                title,
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 16.5,
                  fontWeight: FontWeight.w800,
                  color: semantic.textPrimary,
                  height: 1.45,
                ),
              ),
              if (hint != null) ...[
                const SizedBox(height: AppSpacing.sm),
                Text(
                  hint!,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 13,
                    color: semantic.textSecondary,
                    height: 1.6,
                  ),
                ),
              ],
              if (action != null) ...[
                const SizedBox(height: AppSpacing.xl),
                action!,
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// Shared error-state with retry.
class ErrorStateView extends StatelessWidget {
  final String message;
  final VoidCallback? onRetry;
  final String? retryLabel;

  const ErrorStateView({
    super.key,
    required this.message,
    this.onRetry,
    this.retryLabel,
  });

  @override
  Widget build(BuildContext context) {
    final semantic = AppSemanticColors.of(context);
    final (danger, dangerContainer) = AppTone.danger.resolveColors(context);

    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(AppSpacing.xl),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 340),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Container(
                width: 84,
                height: 84,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: dangerContainer.withValues(alpha: 0.55),
                  shape: BoxShape.circle,
                ),
                child: Container(
                  width: 64,
                  height: 64,
                  decoration: BoxDecoration(
                    color: dangerContainer,
                    shape: BoxShape.circle,
                    border: Border.all(color: danger.withValues(alpha: 0.16)),
                  ),
                  child: Icon(AppIcons.error, size: 30, color: danger),
                ),
              ),
              const SizedBox(height: AppSpacing.lg),
              Text(
                message,
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                  color: semantic.textSecondary,
                  height: 1.6,
                ),
              ),
              if (onRetry != null) ...[
                const SizedBox(height: AppSpacing.xl),
                FilledButton.icon(
                  onPressed: onRetry,
                  icon: const Icon(AppIcons.refresh, size: 18),
                  label: Text(retryLabel ?? AppStrings.of(context).retry),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
