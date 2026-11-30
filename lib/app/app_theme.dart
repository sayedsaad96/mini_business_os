import 'package:material_ui/material_ui.dart';

import '../core/design/app_colors.dart';

class AppTheme {
  const AppTheme._();

  // Primary Merchant Palette (light values; dark variants live in the
  // semantic extension below and in [darkTheme]).
  static const Color slatePrimary = Color(0xFF0F172A);
  static const Color navyPrimary = slatePrimary;
  static const Color slateSecondary = Color(0xFF334155);
  static const Color emeraldAction = Color(0xFF059669);
  static const Color emeraldLight = Color(0xFFECFDF5);
  static const Color amberWarning = Color(0xFFD97706);
  static const Color amberLight = Color(0xFFFFFBEB);
  static const Color roseDanger = Color(0xFFE11D48);
  static const Color roseLight = Color(0xFFFFF1F2);
  static const Color surfaceLight = Color(0xFFF8FAFC);

  // Dark equivalents of the legacy constants.
  static const Color surfaceDark = Color(0xFF020617);
  static const Color emeraldDark = Color(0xFF34D399);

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
      appbarBackground: const Color(0xFFFFFFFF),
      dialogBackground: const Color(0xFFFFFFFF),
      snackBarBackground: slatePrimary,
      snackBarForeground: const Color(0xFFF8FAFC),
      inversePrimaryText: const Color(0xFFF8FAFC),
      actionBackground: emeraldAction,
      actionForeground: Colors.white,
      buttonBorder: const Color(0xFFCBD5E1),
      chipSelectedBackground: emeraldLight,
      chipSelectedForeground: const Color(0xFF065F46),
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
      inputFill: const Color(0xFF0F172A),
      appbarBackground: const Color(0xFF0F172A),
      dialogBackground: const Color(0xFF1E293B),
      snackBarBackground: const Color(0xFFF1F5F9),
      snackBarForeground: const Color(0xFF0F172A),
      inversePrimaryText: const Color(0xFF0F172A),
      actionBackground: emeraldDark,
      actionForeground: const Color(0xFF022C22),
      buttonBorder: const Color(0xFF334155),
      chipSelectedBackground: const Color(0xFF064E3B),
      chipSelectedForeground: const Color(0xFFA7F3D0),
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
      seedColor: isLight ? slatePrimary : const Color(0xFF38BDF8),
      brightness: brightness,
      primary: isLight ? slatePrimary : const Color(0xFF38BDF8),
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
        titleTextStyle: TextStyle(
          fontFamily: fontFamily,
          fontSize: 17,
          fontWeight: FontWeight.w700,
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
          borderRadius: BorderRadius.circular(12),
          side: BorderSide(color: cardBorder),
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: actionBackground,
          foregroundColor: actionForeground,
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
          textStyle: TextStyle(
            fontFamily: fontFamily,
            fontWeight: FontWeight.w700,
            fontSize: 15,
          ),
        ),
      ),
      elevatedButtonTheme: ElevatedButtonThemeData(
        style: ElevatedButton.styleFrom(
          backgroundColor: actionBackground,
          foregroundColor: actionForeground,
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
          textStyle: TextStyle(
            fontFamily: fontFamily,
            fontWeight: FontWeight.w700,
            fontSize: 15,
          ),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: primaryText,
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
          side: BorderSide(color: buttonBorder),
          textStyle: TextStyle(fontFamily: fontFamily, fontWeight: FontWeight.w600, fontSize: 14),
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          foregroundColor: isLight ? emeraldAction : emeraldDark,
          textStyle: TextStyle(fontFamily: fontFamily, fontWeight: FontWeight.w600),
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: inputFill,
        hintStyle: TextStyle(color: faintText, fontSize: 13),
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
          borderSide: BorderSide(color: isLight ? emeraldAction : emeraldDark, width: 2),
        ),
        errorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide(color: semantic.danger),
        ),
        focusedErrorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide(color: semantic.danger, width: 2),
        ),
        prefixIconColor: faintText,
        suffixIconColor: faintText,
      ),
      chipTheme: ChipThemeData(
        backgroundColor: cardBackground,
        side: BorderSide(color: cardBorder),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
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
          fontWeight: FontWeight.w600,
          color: chipSelectedForeground,
        ),
        showCheckmark: false,
      ),
      tabBarTheme: TabBarThemeData(
        labelColor: primaryText,
        unselectedLabelColor: secondaryText,
        labelStyle: TextStyle(fontFamily: fontFamily, fontWeight: FontWeight.w700, fontSize: 14),
        unselectedLabelStyle: TextStyle(fontFamily: fontFamily, fontWeight: FontWeight.w500, fontSize: 14),
        indicatorColor: isLight ? emeraldAction : emeraldDark,
        dividerColor: Colors.transparent,
        overlayColor: WidgetStateProperty.all(Colors.transparent),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: dialogBackground,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        titleTextStyle: TextStyle(
          fontFamily: fontFamily,
          fontSize: 17,
          fontWeight: FontWeight.w700,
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
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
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
        dragHandleColor: faintText,
      ),
      listTileTheme: ListTileThemeData(
        iconColor: secondaryText,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        contentPadding: const EdgeInsets.symmetric(horizontal: 16),
      ),
      navigationRailTheme: NavigationRailThemeData(
        backgroundColor: scaffoldBackground,
        indicatorColor: chipSelectedBackground,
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
      navigationBarTheme: NavigationBarThemeData(
        backgroundColor: appbarBackground,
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
        extendedTextStyle: TextStyle(fontFamily: fontFamily, fontWeight: FontWeight.w700, fontSize: 14),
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
          color: isLight ? slatePrimary : const Color(0xFF334155),
          borderRadius: BorderRadius.circular(8),
        ),
        textStyle: TextStyle(fontFamily: fontFamily, fontSize: 12, color: const Color(0xFFF8FAFC)),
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
