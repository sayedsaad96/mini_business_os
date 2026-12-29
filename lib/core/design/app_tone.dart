import 'package:material_ui/material_ui.dart';

import 'app_colors.dart';

/// Semantic intent shared by KPI cards, status pills and state views.
enum AppTone { neutral, success, warning, danger, info }

extension AppToneColors on AppTone {
  /// (foreground, container) pair resolved from the current brightness.
  (Color, Color) resolveColors(BuildContext context) {
    final s = AppSemanticColors.of(context);
    return switch (this) {
      AppTone.success => (s.success, s.successContainer),
      AppTone.warning => (s.warning, s.warningContainer),
      AppTone.danger => (s.danger, s.dangerContainer),
      AppTone.info => (s.info, s.infoContainer),
      AppTone.neutral => (s.textSecondary, s.innerTile),
    };
  }

  /// High-contrast foreground color intended for text/icons placed directly on
  /// top of the tone's filled container color.
  Color resolveOnContainer(BuildContext context) {
    final s = AppSemanticColors.of(context);
    return switch (this) {
      AppTone.success => s.successOnContainer,
      AppTone.warning => s.warningOnContainer,
      AppTone.danger => s.dangerOnContainer,
      AppTone.info => s.infoOnContainer,
      AppTone.neutral => s.textPrimary,
    };
  }
}
