import 'package:material_ui/material_ui.dart';

import '../design/app_colors.dart';
import '../design/design_tokens.dart';
import 'pressable.dart';

/// The one card style for the whole app: rounded surface, hairline border,
/// optional tap feedback.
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

  const AppCard({
    super.key,
    required this.child,
    this.onTap,
    this.padding,
    this.margin,
    this.radius = AppRadius.md,
    this.background,
    this.borderColor,
    this.gradient,
    this.shadows,
  });

  @override
  Widget build(BuildContext context) {
    final semantic = AppSemanticColors.of(context);
    final effectiveBorder = borderColor ?? semantic.cardBorder;
    final shape = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(radius),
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
            borderRadius: BorderRadius.circular(radius),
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

    if (margin != null) {
      body = Padding(padding: margin!, child: body);
    }
    if (onTap == null) {
      return body;
    }
    return Pressable(onTap: onTap, child: body);
  }
}
