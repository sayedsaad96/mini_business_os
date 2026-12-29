import 'package:material_ui/material_ui.dart';

/// Central design tokens: spacing, radii, shadows, typography, motion durations
/// and curves. Presentation code should reference these instead of hand-typed
/// numbers so light/dark and future theme tweaks stay in one place.
class AppSpacing {
  const AppSpacing._();

  static const double xs = 4;
  static const double sm = 8;
  static const double md = 12;
  static const double lg = 16;
  static const double xl = 24;
  static const double xxl = 32;
}

class AppRadius {
  const AppRadius._();

  /// Small chips, inner tiles, tags.
  static const double sm = 8;

  /// Standard cards, inputs.
  static const double md = 12;

  /// Prominent cards, hero surfaces.
  static const double lg = 16;

  /// Dialogs and bottom sheets.
  static const double xl = 20;

  /// Featured shells, auth cards, large modals.
  static const double xxl = 24;

  static const BorderRadius cardBorder = BorderRadius.all(Radius.circular(lg));
  static const BorderRadius heroBorder = BorderRadius.all(Radius.circular(xl));
  static const BorderRadius dialogBorder = BorderRadius.all(Radius.circular(xxl));
  static const BorderRadius pill = BorderRadius.all(Radius.circular(999));
}

/// Soft ambient shadow presets calibrated for calm fintech light & dark surfaces.
class AppShadows {
  const AppShadows._();

  static List<BoxShadow> subtle(Brightness brightness) {
    if (brightness == Brightness.dark) {
      return const [
        BoxShadow(
          color: Color(0x33000000),
          blurRadius: 12,
          offset: Offset(0, 4),
        ),
      ];
    }
    return const [
      BoxShadow(
        color: Color(0x0A14171A),
        blurRadius: 12,
        offset: Offset(0, 3),
      ),
    ];
  }

  static List<BoxShadow> elevated(Brightness brightness) {
    if (brightness == Brightness.dark) {
      return const [
        BoxShadow(
          color: Color(0x4D000000),
          blurRadius: 24,
          offset: Offset(0, 8),
        ),
      ];
    }
    return const [
      BoxShadow(
        color: Color(0x0D14171A),
        blurRadius: 24,
        offset: Offset(0, 8),
      ),
      BoxShadow(
        color: Color(0x0614171A),
        blurRadius: 6,
        offset: Offset(0, 2),
      ),
    ];
  }
}

/// Typography feature helpers shared across money, quantities, and KPI displays.
class AppTypography {
  const AppTypography._();

  static const List<FontFeature> tabularFigures = [
    FontFeature.tabularFigures(),
  ];
}

/// Motion tokens. Every UI animation stays at or below [slow] (300ms budget).
class AppDurations {
  const AppDurations._();

  /// Press feedback, selection states.
  static const Duration fast = Duration(milliseconds: 160);

  /// Entrances, state transitions, tab switches.
  static const Duration base = Duration(milliseconds: 250);

  /// Large surfaces only (dialogs, sheets); must not exceed 300ms for UI.
  static const Duration slow = Duration(milliseconds: 300);

  /// Stagger step between consecutive items; total stagger is capped by
  /// [maxStaggerDelay] so lists never feel sluggish.
  static const Duration staggerStep = Duration(milliseconds: 40);
  static const Duration maxStaggerDelay = Duration(milliseconds: 320);
}

class AppCurves {
  const AppCurves._();

  /// Entrances and exits: starts fast, feels responsive.
  static const Curve enter = Curves.easeOutCubic;

  /// On-screen movement (expansion, slide between states).
  static const Curve move = Curves.fastEaseInToSlowEaseOut;

  /// Color/opacity cross-fades.
  static const Curve fade = Curves.easeOut;

  /// Material 3 emphasized decelerate for hero surfaces.
  static const Curve emphasized = Cubic(0.05, 0.7, 0.1, 1.0);
}
