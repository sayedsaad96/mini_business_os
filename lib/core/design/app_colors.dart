import 'package:material_ui/material_ui.dart';

/// Semantic color tokens resolved per brightness via [ThemeExtension].
///
/// Screens read these with [AppSemanticColors.of] instead of hardcoding
/// hex values, so light and dark mode both work everywhere.
@immutable
class AppSemanticColors extends ThemeExtension<AppSemanticColors> {
  final Color cardBackground;
  final Color surfaceSubtle;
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
    required this.surfaceSubtle,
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
          surfaceSubtle: const Color(0xFFEFECE6),
          cardBorder: const Color(0xFFE6E2D8),
          innerTile: const Color(0xFFF3F1EC),
          textPrimary: const Color(0xFF14171A),
          textSecondary: const Color(0xFF525860),
          textFaint: const Color(0xFF8C929A),
          gridDivider: const Color(0xFFECE8DF),
          success: const Color(0xFF0A7A5A),
          successContainer: const Color(0xFFE6F5EF),
          successOnContainer: const Color(0xFF064E3B),
          warning: const Color(0xFFB45309),
          warningContainer: const Color(0xFFFEF6E4),
          warningOnContainer: const Color(0xFF78350F),
          danger: const Color(0xFFC81E3A),
          dangerContainer: const Color(0xFFFDECEF),
          dangerOnContainer: const Color(0xFF881337),
          info: const Color(0xFF1D5FD1),
          infoContainer: const Color(0xFFEAF1FD),
          infoOnContainer: const Color(0xFF123C8A),
        );

  const AppSemanticColors.dark()
      : this(
          cardBackground: const Color(0xFF181D23),
          surfaceSubtle: const Color(0xFF14181D),
          cardBorder: const Color(0xFF272E38),
          innerTile: const Color(0xFF222831),
          textPrimary: const Color(0xFFF3F4F6),
          textSecondary: const Color(0xFF9CA3AF),
          textFaint: const Color(0xFF6B7280),
          gridDivider: const Color(0xFF222831),
          success: const Color(0xFF2DD4A0),
          successContainer: const Color(0xFF0D2D24),
          successOnContainer: const Color(0xFFA7F3D0),
          warning: const Color(0xFFF5B742),
          warningContainer: const Color(0xFF2F220B),
          warningOnContainer: const Color(0xFFFDE68A),
          danger: const Color(0xFFF87171),
          dangerContainer: const Color(0xFF35121A),
          dangerOnContainer: const Color(0xFFFECACA),
          info: const Color(0xFF60A5FA),
          infoContainer: const Color(0xFF13263E),
          infoOnContainer: const Color(0xFFBFDBFE),
        );

  static AppSemanticColors of(BuildContext context) {
    final extension = Theme.of(context).extension<AppSemanticColors>();
    return extension ?? const AppSemanticColors.light();
  }

  @override
  AppSemanticColors copyWith({
    Color? cardBackground,
    Color? surfaceSubtle,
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
      surfaceSubtle: surfaceSubtle ?? this.surfaceSubtle,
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
      surfaceSubtle: Color.lerp(surfaceSubtle, other.surfaceSubtle, t)!,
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
