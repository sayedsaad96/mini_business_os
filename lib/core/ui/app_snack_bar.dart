import 'package:material_ui/material_ui.dart';

import '../design/app_colors.dart';
import '../design/app_icons.dart';
import '../design/design_tokens.dart';

enum AppSnackBarType { success, error, info, warning }

/// The one way to show feedback toasts, so success/error/info all look
/// and behave the same across screens.
void showAppSnackBar(
  BuildContext context,
  String message, {
  AppSnackBarType type = AppSnackBarType.info,
  VoidCallback? action,
  String? actionLabel,
}) {
  final semantic = AppSemanticColors.of(context);
  final dark = Theme.of(context).brightness == Brightness.dark;

  final background = dark ? const Color(0xFFF3F4F6) : const Color(0xFF14171A);
  final foreground = dark ? const Color(0xFF14171A) : const Color(0xFFF6F5F1);

  final Color accent = switch (type) {
    AppSnackBarType.success =>
      dark ? const Color(0xFF0A7A5A) : const Color(0xFF2DD4A0),
    AppSnackBarType.error =>
      dark ? const Color(0xFFC81E3A) : const Color(0xFFF87171),
    AppSnackBarType.warning =>
      dark ? const Color(0xFFB45309) : const Color(0xFFF5B742),
    AppSnackBarType.info =>
      dark ? const Color(0xFF1D5FD1) : semantic.info,
  };

  final icon = switch (type) {
    AppSnackBarType.success => AppIcons.success,
    AppSnackBarType.error => AppIcons.error,
    AppSnackBarType.warning => AppIcons.warning,
    AppSnackBarType.info => AppIcons.info,
  };

  ScaffoldMessenger.of(context).showSnackBar(
    SnackBar(
      content: Row(
        children: [
          Container(
            width: 28,
            height: 28,
            decoration: BoxDecoration(
              color: accent.withValues(alpha: dark ? 0.14 : 0.18),
              borderRadius: BorderRadius.circular(AppRadius.sm),
            ),
            child: Icon(icon, size: 16, color: accent),
          ),
          const SizedBox(width: AppSpacing.md),
          Expanded(
            child: Text(
              message,
              style: TextStyle(
                color: foreground,
                fontWeight: FontWeight.w600,
                fontSize: 13.5,
              ),
            ),
          ),
        ],
      ),
      backgroundColor: background,
      behavior: SnackBarBehavior.floating,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
      ),
      action: (action != null && actionLabel != null)
          ? SnackBarAction(
              label: actionLabel,
              textColor: accent,
              onPressed: action,
            )
          : null,
    ),
  );
}
