import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../design/design_tokens.dart';

/// Fade + small vertical slide entrance, staggered by [index].
///
/// Rules of use:
/// - Dashboard cards, KPI rows and other occasional surfaces only.
/// - Never wrap high-frequency lists (POS catalog, cart rows).
/// - Transform/opacity only; respects the system reduced-motion setting.
class StaggeredEntrance extends StatelessWidget {
  final int index;
  final Widget child;

  /// Vertical slide distance in logical pixels.
  final double offset;

  const StaggeredEntrance({
    super.key,
    required this.index,
    required this.child,
    this.offset = 12,
  });

  @override
  Widget build(BuildContext context) {
    if (MediaQuery.of(context).disableAnimations) {
      return child;
    }
    final delayMs = math.min(
      index * AppDurations.staggerStep.inMilliseconds,
      AppDurations.maxStaggerDelay.inMilliseconds,
    );
    final totalMs = AppDurations.base.inMilliseconds + delayMs;
    final start = totalMs == 0 ? 0.0 : delayMs / totalMs;

    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0.0, end: 1.0),
      duration: Duration(milliseconds: totalMs),
      curve: Interval(start, 1.0, curve: AppCurves.enter),
      builder: (context, t, child) {
        return Opacity(
          opacity: t,
          child: Transform.translate(
            offset: Offset(0, (1 - t) * offset),
            child: child,
          ),
        );
      },
      child: child,
    );
  }
}

/// Cross-fades between children whenever [child]'s key changes.
/// Use it around loading→content→error swaps so state changes never teleport.
class AppSwitcher extends StatelessWidget {
  final Widget child;
  final Duration duration;

  const AppSwitcher({
    super.key,
    required this.child,
    this.duration = const Duration(milliseconds: 200),
  });

  @override
  Widget build(BuildContext context) {
    if (MediaQuery.of(context).disableAnimations) {
      return child;
    }
    return AnimatedSwitcher(
      duration: duration,
      switchInCurve: AppCurves.fade,
      switchOutCurve: AppCurves.fade,
      layoutBuilder: (currentChild, previousChildren) {
        return Stack(
          alignment: Alignment.topCenter,
          children: <Widget>[
            ...previousChildren,
            ?currentChild,
          ],
        );
      },
      child: child,
    );
  }
}

/// Animates a numeric value from zero (or its previous value) upward.
/// [formatter] renders the double the way the screen already formats money.
class CountUpText extends StatelessWidget {
  final double value;
  final String Function(double value) formatter;
  final TextStyle? style;
  final TextAlign? textAlign;
  final int? maxLines;
  final TextOverflow? overflow;

  const CountUpText({
    super.key,
    required this.value,
    required this.formatter,
    this.style,
    this.textAlign,
    this.maxLines,
    this.overflow,
  });

  @override
  Widget build(BuildContext context) {
    if (MediaQuery.of(context).disableAnimations) {
      return Text(
        formatter(value),
        style: style,
        textAlign: textAlign,
        maxLines: maxLines,
        overflow: overflow,
      );
    }
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0.0, end: value),
      duration: const Duration(milliseconds: 400),
      curve: AppCurves.enter,
      builder: (context, t, _) => Text(
        formatter(t),
        style: style,
        textAlign: textAlign,
        maxLines: maxLines,
        overflow: overflow,
      ),
    );
  }
}
