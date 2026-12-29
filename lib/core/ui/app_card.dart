import 'package:material_ui/material_ui.dart';

import '../design/app_colors.dart';
import '../design/design_tokens.dart';
import 'pressable.dart';

/// The one card style for the whole app: rounded surface, hairline border,
/// subtle ambient shadow, and optional tap feedback.
///
/// Built on [Material] so ListTiles/InkWells inside it keep their ink
/// splashes (a plain DecoratedBox would swallow them).
class AppCard extends StatelessWidget {
  final Widget child;
  final VoidCallback? onTap;
  final EdgeInsetsGeometry? padding;
  final EdgeInsetsGeometry? margin;
  final double radius;
  final Color? background;
  final Color? borderColor;
  final Gradient? gradient;
  final List<BoxShadow>? shadows;
  final bool elevated;

  const AppCard({
    super.key,
    required this.child,
    this.onTap,
    this.padding,
    this.margin,
    this.radius = AppRadius.lg,
    this.background,
    this.borderColor,
    this.gradient,
    this.shadows,
    this.elevated = true,
  });

  @override
  Widget build(BuildContext context) {
    final semantic = AppSemanticColors.of(context);
    final effectiveBorder = borderColor ?? semantic.cardBorder;
    final effectiveShadows = shadows ??
        (elevated ? AppShadows.subtle(Theme.of(context).brightness) : null);
    final borderRadius = BorderRadius.circular(radius);
    final shape = RoundedRectangleBorder(
      borderRadius: borderRadius,
      side: BorderSide(color: effectiveBorder),
    );

    final content = Padding(
      padding: padding ?? const EdgeInsets.all(AppSpacing.lg),
      child: child,
    );

    Widget body;
    if (gradient != null) {
      body = Material(
        color: Colors.transparent,
        shape: shape,
        clipBehavior: Clip.antiAlias,
        child: Ink(
          decoration: BoxDecoration(
            gradient: gradient,
            borderRadius: borderRadius,
            border: Border.all(color: effectiveBorder),
          ),
          child: content,
        ),
      );
    } else {
      body = Material(
        color: background ?? semantic.cardBackground,
        shape: shape,
        clipBehavior: Clip.antiAlias,
        child: content,
      );
    }

    if (effectiveShadows != null && effectiveShadows.isNotEmpty) {
      body = DecoratedBox(
        decoration: BoxDecoration(
          borderRadius: borderRadius,
          boxShadow: effectiveShadows,
        ),
        child: body,
      );
    }

    if (onTap != null) {
      body = Pressable(
        onTap: onTap,
        borderRadius: borderRadius,
        child: body,
      );
    }
    if (margin != null) {
      body = Padding(padding: margin!, child: body);
    }
    return body;
  }
}
