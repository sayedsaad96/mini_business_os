import 'package:material_ui/material_ui.dart';

/// Semantic color tokens resolved per brightness via [ThemeExtension].
///
/// Screens read these with [AppSemanticColors.of] instead of hardcoding
/// hex values, so light and dark mode both work everywhere.
@immutable
class AppSemanticColors extends ThemeExtension<AppSemanticColors> {
  final Color cardBackground;
  final Color cardBorder;
  final Color innerTile; // tinted icon tiles inside cards
  final Color textPrimary;
  final Color textSecondary;
  final Color textFaint;
  final Color gridDivider;
  final Color success;
  final Color successContainer;
  final Color successOnContainer;
  final Color warning;
  final Color warningContainer;
  final Color warningOnContainer;
  final Color danger;
  final Color dangerContainer;
  final Color dangerOnContainer;
  final Color info;
  final Color infoContainer;
  final Color infoOnContainer;

  const AppSemanticColors({
    required this.cardBackground,
    required this.cardBorder,
    required this.innerTile,
    required this.textPrimary,
    required this.textSecondary,
    required this.textFaint,
    required this.gridDivider,
    required this.success,
    required this.successContainer,
    required this.successOnContainer,
    required this.warning,
    required this.warningContainer,
    required this.warningOnContainer,
    required this.danger,
    required this.dangerContainer,
    required this.dangerOnContainer,
    required this.info,
    required this.infoContainer,
    required this.infoOnContainer,
  });

  const AppSemanticColors.light()
      : this(
          cardBackground: const Color(0xFFFFFFFF),
          cardBorder: const Color(0xFFE2E8F0),
          innerTile: const Color(0xFFF1F5F9),
          textPrimary: const Color(0xFF0F172A),
          textSecondary: const Color(0xFF475569),
          textFaint: const Color(0xFF94A3B8),
          gridDivider: const Color(0xFFE2E8F0),
          success: const Color(0xFF059669),
          successContainer: const Color(0xFFECFDF5),
          successOnContainer: const Color(0xFF065F46),
          warning: const Color(0xFFD97706),
          warningContainer: const Color(0xFFFFFBEB),
          warningOnContainer: const Color(0xFF92400E),
          danger: const Color(0xFFE11D48),
          dangerContainer: const Color(0xFFFFF1F2),
          dangerOnContainer: const Color(0xFF9F1239),
          info: const Color(0xFF0284C7),
          infoContainer: const Color(0xFFE0F2FE),
          infoOnContainer: const Color(0xFF075985),
        );

  const AppSemanticColors.dark()
      : this(
          cardBackground: const Color(0xFF1E293B),
          cardBorder: const Color(0xFF334155),
          innerTile: const Color(0xFF334155),
          textPrimary: const Color(0xFFF1F5F9),
          textSecondary: const Color(0xFF94A3B8),
          textFaint: const Color(0xFF64748B),
          gridDivider: const Color(0xFF334155),
          success: const Color(0xFF34D399),
          successContainer: const Color(0xFF064E3B),
          successOnContainer: const Color(0xFFA7F3D0),
          warning: const Color(0xFFFBBF24),
          warningContainer: const Color(0xFF451A03),
          warningOnContainer: const Color(0xFFFDE68A),
          danger: const Color(0xFFFB7185),
          dangerContainer: const Color(0xFF4C0519),
          dangerOnContainer: const Color(0xFFFDA4AF),
          info: const Color(0xFF38BDF8),
          infoContainer: const Color(0xFF0C4A6E),
          infoOnContainer: const Color(0xFFBAE6FD),
        );

  static AppSemanticColors of(BuildContext context) {
    final extension = Theme.of(context).extension<AppSemanticColors>();
    return extension ?? const AppSemanticColors.light();
  }

  @override
  AppSemanticColors copyWith({
    Color? cardBackground,
    Color? cardBorder,
    Color? innerTile,
    Color? textPrimary,
    Color? textSecondary,
    Color? textFaint,
    Color? gridDivider,
    Color? success,
    Color? successContainer,
    Color? successOnContainer,
    Color? warning,
    Color? warningContainer,
    Color? warningOnContainer,
    Color? danger,
    Color? dangerContainer,
    Color? dangerOnContainer,
    Color? info,
    Color? infoContainer,
    Color? infoOnContainer,
  }) {
    return AppSemanticColors(
      cardBackground: cardBackground ?? this.cardBackground,
      cardBorder: cardBorder ?? this.cardBorder,
      innerTile: innerTile ?? this.innerTile,
      textPrimary: textPrimary ?? this.textPrimary,
      textSecondary: textSecondary ?? this.textSecondary,
      textFaint: textFaint ?? this.textFaint,
      gridDivider: gridDivider ?? this.gridDivider,
      success: success ?? this.success,
      successContainer: successContainer ?? this.successContainer,
      successOnContainer: successOnContainer ?? this.successOnContainer,
      warning: warning ?? this.warning,
      warningContainer: warningContainer ?? this.warningContainer,
      warningOnContainer: warningOnContainer ?? this.warningOnContainer,
      danger: danger ?? this.danger,
      dangerContainer: dangerContainer ?? this.dangerContainer,
      dangerOnContainer: dangerOnContainer ?? this.dangerOnContainer,
      info: info ?? this.info,
      infoContainer: infoContainer ?? this.infoContainer,
      infoOnContainer: infoOnContainer ?? this.infoOnContainer,
    );
  }

  @override
  AppSemanticColors lerp(ThemeExtension<AppSemanticColors>? other, double t) {
    if (other is! AppSemanticColors) {
      return this;
    }
    return AppSemanticColors(
      cardBackground: Color.lerp(cardBackground, other.cardBackground, t)!,
      cardBorder: Color.lerp(cardBorder, other.cardBorder, t)!,
      innerTile: Color.lerp(innerTile, other.innerTile, t)!,
      textPrimary: Color.lerp(textPrimary, other.textPrimary, t)!,
      textSecondary: Color.lerp(textSecondary, other.textSecondary, t)!,
      textFaint: Color.lerp(textFaint, other.textFaint, t)!,
      gridDivider: Color.lerp(gridDivider, other.gridDivider, t)!,
      success: Color.lerp(success, other.success, t)!,
      successContainer: Color.lerp(successContainer, other.successContainer, t)!,
      successOnContainer: Color.lerp(successOnContainer, other.successOnContainer, t)!,
      warning: Color.lerp(warning, other.warning, t)!,
      warningContainer: Color.lerp(warningContainer, other.warningContainer, t)!,
      warningOnContainer: Color.lerp(warningOnContainer, other.warningOnContainer, t)!,
      danger: Color.lerp(danger, other.danger, t)!,
      dangerContainer: Color.lerp(dangerContainer, other.dangerContainer, t)!,
      dangerOnContainer: Color.lerp(dangerOnContainer, other.dangerOnContainer, t)!,
      info: Color.lerp(info, other.info, t)!,
      infoContainer: Color.lerp(infoContainer, other.infoContainer, t)!,
      infoOnContainer: Color.lerp(infoOnContainer, other.infoOnContainer, t)!,
    );
  }
}
