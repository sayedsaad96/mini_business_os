import 'package:material_ui/material_ui.dart';

import '../core/design/app_colors.dart';

class AppTheme {
  const AppTheme._();

  // Primary Merchant Palette (light values; dark variants live in the
  // semantic extension below and in [darkTheme]).
  static const Color slatePrimary = Color(0xFF14171A);
  static const Color navyPrimary = slatePrimary;
  static const Color slateSecondary = Color(0xFF525860);
  static const Color emeraldAction = Color(0xFF0A7A5A);
  static const Color emeraldLight = Color(0xFFE6F5EF);
  static const Color amberWarning = Color(0xFFB45309);
  static const Color amberLight = Color(0xFFFEF6E4);
  static const Color roseDanger = Color(0xFFC81E3A);
  static const Color roseLight = Color(0xFFFDECEF);
  static const Color surfaceLight = Color(0xFFF6F5F1);

  // Dark equivalents of the legacy constants.
  static const Color surfaceDark = Color(0xFF0E1114);
  static const Color emeraldDark = Color(0xFF2DD4A0);

  static const String fontFamily = 'Cairo';

  static ThemeData get lightTheme {
    const semantic = AppSemanticColors.light();
    return _buildTheme(
      brightness: Brightness.light,
      semantic: semantic,
      scaffoldBackground: surfaceLight,
      cardBackground: semantic.cardBackground,
      cardBorder: semantic.cardBorder,
      primaryText: semantic.textPrimary,
      secondaryText: semantic.textSecondary,
      faintText: semantic.textFaint,
      inputFill: const Color(0xFFFFFFFF),
      appbarBackground: surfaceLight,
      dialogBackground: const Color(0xFFFFFFFF),
      snackBarBackground: slatePrimary,
      snackBarForeground: const Color(0xFFF6F5F1),
      inversePrimaryText: const Color(0xFFF6F5F1),
      actionBackground: emeraldAction,
      actionForeground: Colors.white,
      buttonBorder: const Color(0xFFDDD8CC),
      chipSelectedBackground: semantic.successContainer,
      chipSelectedForeground: semantic.successOnContainer,
    );
  }

  static ThemeData get darkTheme {
    const semantic = AppSemanticColors.dark();
    return _buildTheme(
      brightness: Brightness.dark,
      semantic: semantic,
      scaffoldBackground: surfaceDark,
      cardBackground: semantic.cardBackground,
      cardBorder: semantic.cardBorder,
      primaryText: semantic.textPrimary,
      secondaryText: semantic.textSecondary,
      faintText: semantic.textFaint,
      inputFill: const Color(0xFF181D23),
      appbarBackground: surfaceDark,
      dialogBackground: const Color(0xFF1C2229),
      snackBarBackground: const Color(0xFFF3F4F6),
      snackBarForeground: const Color(0xFF14171A),
      inversePrimaryText: const Color(0xFF14171A),
      actionBackground: emeraldDark,
      actionForeground: const Color(0xFF052E22),
      buttonBorder: const Color(0xFF2D3540),
      chipSelectedBackground: semantic.successContainer,
      chipSelectedForeground: semantic.successOnContainer,
    );
  }

  static ThemeData _buildTheme({
    required Brightness brightness,
    required AppSemanticColors semantic,
    required Color scaffoldBackground,
    required Color cardBackground,
    required Color cardBorder,
    required Color primaryText,
    required Color secondaryText,
    required Color faintText,
    required Color inputFill,
    required Color appbarBackground,
    required Color dialogBackground,
    required Color snackBarBackground,
    required Color snackBarForeground,
    required Color inversePrimaryText,
    required Color actionBackground,
    required Color actionForeground,
    required Color buttonBorder,
    required Color chipSelectedBackground,
    required Color chipSelectedForeground,
  }) {
    final isLight = brightness == Brightness.light;

    final colorScheme = ColorScheme.fromSeed(
      seedColor: isLight ? emeraldAction : emeraldDark,
      brightness: brightness,
      primary: isLight ? slatePrimary : emeraldDark,
      secondary: isLight ? emeraldAction : emeraldDark,
      surface: scaffoldBackground,
    );

    // "tall" is Material's own variant for tall scripts like Arabic:
    // taller line heights, no Latin letter-spacing.
    final baseTextTheme = Typography.material2021(platform: TargetPlatform.windows)
        .tall
        .apply(fontFamily: fontFamily, bodyColor: primaryText, displayColor: primaryText);

    return ThemeData(
      useMaterial3: true,
      brightness: brightness,
      fontFamily: fontFamily,
      colorScheme: colorScheme,
      scaffoldBackgroundColor: scaffoldBackground,
      extensions: [semantic],
      textTheme: baseTextTheme,
      appBarTheme: AppBarTheme(
        backgroundColor: appbarBackground,
        foregroundColor: primaryText,
        surfaceTintColor: Colors.transparent,
        centerTitle: false,
        elevation: 0,
        scrolledUnderElevation: 0,
        shape: Border(bottom: BorderSide(color: semantic.gridDivider)),
        titleTextStyle: TextStyle(
          fontFamily: fontFamily,
          fontSize: 17,
          fontWeight: FontWeight.w800,
          color: primaryText,
        ),
        iconTheme: IconThemeData(color: secondaryText),
      ),
      cardTheme: CardThemeData(
        color: cardBackground,
        elevation: 0,
        shadowColor: Colors.transparent,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: BorderSide(color: cardBorder),
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          elevation: 0,
          minimumSize: const Size(0, 46),
          backgroundColor: actionBackground,
          foregroundColor: actionForeground,
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 13),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
          textStyle: const TextStyle(
            fontFamily: fontFamily,
            fontWeight: FontWeight.w700,
            fontSize: 15,
          ),
        ),
      ),
      elevatedButtonTheme: ElevatedButtonThemeData(
        style: ElevatedButton.styleFrom(
          elevation: 0,
          minimumSize: const Size(0, 46),
          backgroundColor: actionBackground,
          foregroundColor: actionForeground,
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 13),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
          textStyle: const TextStyle(
            fontFamily: fontFamily,
            fontWeight: FontWeight.w700,
            fontSize: 15,
          ),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          minimumSize: const Size(0, 44),
          foregroundColor: primaryText,
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
          side: BorderSide(color: buttonBorder),
          textStyle: const TextStyle(fontFamily: fontFamily, fontWeight: FontWeight.w600, fontSize: 14),
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          foregroundColor: isLight ? emeraldAction : emeraldDark,
          textStyle: const TextStyle(fontFamily: fontFamily, fontWeight: FontWeight.w700),
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: inputFill,
        errorMaxLines: 4,
        helperMaxLines: 4,
        hintStyle: TextStyle(color: secondaryText, fontSize: 13),
        labelStyle: TextStyle(color: secondaryText, fontSize: 13),
        contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide(color: cardBorder),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide(color: cardBorder),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide(color: isLight ? emeraldAction : emeraldDark, width: 1.8),
        ),
        errorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide(color: semantic.danger),
        ),
        focusedErrorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide(color: semantic.danger, width: 1.8),
        ),
        prefixIconColor: secondaryText,
        suffixIconColor: secondaryText,
      ),
      chipTheme: ChipThemeData(
        backgroundColor: cardBackground,
        side: BorderSide(color: cardBorder),
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(999)),
        labelStyle: TextStyle(
          fontFamily: fontFamily,
          fontSize: 12.5,
          fontWeight: FontWeight.w600,
          color: secondaryText,
        ),
        selectedColor: chipSelectedBackground,
        secondaryLabelStyle: TextStyle(
          fontFamily: fontFamily,
          fontSize: 12.5,
          fontWeight: FontWeight.w700,
          color: chipSelectedForeground,
        ),
        showCheckmark: false,
      ),
      tabBarTheme: TabBarThemeData(
        labelColor: primaryText,
        unselectedLabelColor: secondaryText,
        labelStyle: const TextStyle(fontFamily: fontFamily, fontWeight: FontWeight.w700, fontSize: 14),
        unselectedLabelStyle: const TextStyle(fontFamily: fontFamily, fontWeight: FontWeight.w500, fontSize: 14),
        indicator: UnderlineTabIndicator(
          borderSide: BorderSide(
            color: isLight ? emeraldAction : emeraldDark,
            width: 2.5,
          ),
          borderRadius: const BorderRadius.vertical(top: Radius.circular(3)),
        ),
        indicatorColor: isLight ? emeraldAction : emeraldDark,
        dividerColor: semantic.gridDivider,
        overlayColor: WidgetStateProperty.all(Colors.transparent),
      ),
      dialogTheme: DialogThemeData(
        insetPadding: const EdgeInsets.all(16),
        backgroundColor: dialogBackground,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
        titleTextStyle: TextStyle(
          fontFamily: fontFamily,
          fontSize: 17,
          fontWeight: FontWeight.w800,
          color: primaryText,
        ),
        contentTextStyle: TextStyle(
          fontFamily: fontFamily,
          fontSize: 14,
          height: 1.6,
          color: secondaryText,
        ),
      ),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        backgroundColor: snackBarBackground,
        contentTextStyle: TextStyle(
          fontFamily: fontFamily,
          fontSize: 13.5,
          fontWeight: FontWeight.w600,
          color: snackBarForeground,
        ),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
        insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      ),
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: cardBackground,
        surfaceTintColor: Colors.transparent,
        modalBackgroundColor: cardBackground,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
        ),
        showDragHandle: true,
        dragHandleColor: faintText.withValues(alpha: 0.6),
      ),
      listTileTheme: ListTileThemeData(
        iconColor: secondaryText,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        contentPadding: const EdgeInsets.symmetric(horizontal: 16),
      ),
      navigationRailTheme: NavigationRailThemeData(
        backgroundColor: semantic.surfaceSubtle,
        indicatorColor: semantic.successContainer,
        indicatorShape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        selectedIconTheme: IconThemeData(color: isLight ? emeraldAction : emeraldDark),
        unselectedIconTheme: IconThemeData(color: secondaryText),
        selectedLabelTextStyle: TextStyle(
          fontFamily: fontFamily,
          fontWeight: FontWeight.w700,
          color: primaryText,
        ),
        unselectedLabelTextStyle: TextStyle(
          fontFamily: fontFamily,
          fontWeight: FontWeight.w500,
          color: secondaryText,
        ),
      ),
      bottomNavigationBarTheme: BottomNavigationBarThemeData(
        backgroundColor: cardBackground,
        elevation: 0,
        type: BottomNavigationBarType.fixed,
        selectedItemColor: isLight ? emeraldAction : emeraldDark,
        unselectedItemColor: secondaryText,
        selectedLabelStyle: const TextStyle(
          fontFamily: fontFamily,
          fontSize: 11.5,
          fontWeight: FontWeight.w700,
        ),
        unselectedLabelStyle: const TextStyle(
          fontFamily: fontFamily,
          fontSize: 11.5,
          fontWeight: FontWeight.w500,
        ),
      ),
      navigationBarTheme: NavigationBarThemeData(
        backgroundColor: cardBackground,
        indicatorColor: chipSelectedBackground,
        iconTheme: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.selected)) {
            return IconThemeData(color: isLight ? emeraldAction : emeraldDark);
          }
          return IconThemeData(color: secondaryText);
        }),
        labelTextStyle: WidgetStateProperty.resolveWith((states) {
          final selected = states.contains(WidgetState.selected);
          return TextStyle(
            fontFamily: fontFamily,
            fontSize: 11.5,
            fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
            color: selected ? primaryText : secondaryText,
          );
        }),
      ),
      floatingActionButtonTheme: FloatingActionButtonThemeData(
        backgroundColor: actionBackground,
        foregroundColor: actionForeground,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        elevation: 2,
        extendedTextStyle: const TextStyle(fontFamily: fontFamily, fontWeight: FontWeight.w700, fontSize: 14),
      ),
      progressIndicatorTheme: ProgressIndicatorThemeData(
        color: isLight ? emeraldAction : emeraldDark,
        linearTrackColor: semantic.innerTile,
        circularTrackColor: semantic.innerTile,
      ),
      dividerTheme: DividerThemeData(color: semantic.gridDivider, thickness: 1, space: 1),
      popupMenuTheme: PopupMenuThemeData(
        color: dialogBackground,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
        elevation: 3,
        textStyle: TextStyle(fontFamily: fontFamily, fontSize: 13.5, color: primaryText),
      ),
      dropdownMenuTheme: DropdownMenuThemeData(
        menuStyle: MenuStyle(
          backgroundColor: WidgetStateProperty.all(dialogBackground),
          surfaceTintColor: WidgetStateProperty.all(Colors.transparent),
          shape: WidgetStateProperty.all(
            RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
          ),
        ),
      ),
      switchTheme: SwitchThemeData(
        thumbColor: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.selected)) return Colors.white;
          return cardBackground;
        }),
        trackColor: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.selected)) {
            return isLight ? emeraldAction : emeraldDark;
          }
          return semantic.innerTile;
        }),
      ),
      checkboxTheme: CheckboxThemeData(
        fillColor: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.selected)) {
            return isLight ? emeraldAction : emeraldDark;
          }
          return Colors.transparent;
        }),
        side: BorderSide(color: buttonBorder),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(5)),
      ),
      radioTheme: RadioThemeData(
        fillColor: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.selected)) {
            return isLight ? emeraldAction : emeraldDark;
          }
          return secondaryText;
        }),
      ),
      tooltipTheme: TooltipThemeData(
        decoration: BoxDecoration(
          color: isLight ? slatePrimary : const Color(0xFF272E38),
          borderRadius: BorderRadius.circular(8),
        ),
        textStyle: const TextStyle(fontFamily: fontFamily, fontSize: 12, color: Color(0xFFF6F5F1)),
        waitDuration: const Duration(milliseconds: 450),
      ),
      pageTransitionsTheme: const PageTransitionsTheme(
        builders: {
          TargetPlatform.android: FadeForwardsPageTransitionsBuilder(),
          TargetPlatform.windows: FadeForwardsPageTransitionsBuilder(),
          TargetPlatform.macOS: FadeForwardsPageTransitionsBuilder(),
          TargetPlatform.linux: FadeForwardsPageTransitionsBuilder(),
          TargetPlatform.iOS: FadeForwardsPageTransitionsBuilder(),
        },
      ),
      visualDensity: VisualDensity.adaptivePlatformDensity,
      splashFactory: InkRipple.splashFactory,
    );
  }
}
