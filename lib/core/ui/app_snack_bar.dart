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

  final (Color foreground, Color background) = switch (type) {
    AppSnackBarType.success => (
      dark ? const Color(0xFF022C22) : Colors.white,
      dark ? semantic.success : const Color(0xFF0F172A)
    ),
    AppSnackBarType.error => (
      dark ? const Color(0xFF4C0519) : Colors.white,
      dark ? semantic.danger : const Color(0xFF0F172A)
    ),
    AppSnackBarType.warning => (
      dark ? const Color(0xFF451A03) : Colors.white,
      dark ? semantic.warning : const Color(0xFF0F172A)
    ),
    AppSnackBarType.info => (
      dark ? const Color(0xFF0F172A) : Colors.white,
      dark ? const Color(0xFFF1F5F9) : const Color(0xFF0F172A)
    ),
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
          Icon(icon, size: 18, color: foreground),
          const SizedBox(width: AppSpacing.md),
          Expanded(
            child: Text(
              message,
              style: TextStyle(color: foreground, fontWeight: FontWeight.w600, fontSize: 13.5),
            ),
          ),
        ],
      ),
      backgroundColor: background,
      behavior: SnackBarBehavior.floating,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(AppRadius.md)),
      action: (action != null && actionLabel != null)
          ? SnackBarAction(
              label: actionLabel,
              textColor: foreground,
              onPressed: action,
            )
          : null,
    ),
  );
}
