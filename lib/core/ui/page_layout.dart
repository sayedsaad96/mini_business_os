import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../design/app_tone.dart';
import '../design/design_tokens.dart';

/// Consistent AppBar title with a small tinted rounded icon tile and
/// overflow-safe single-line label.
class AppBarTitle extends StatelessWidget {
  final IconData icon;
  final String title;
  final AppTone tone;

  const AppBarTitle({
    super.key,
    required this.icon,
    required this.title,
    this.tone = AppTone.success,
  });

  @override
  Widget build(BuildContext context) {
    final (accent, container) = tone.resolveColors(context);

    return Row(
      children: [
        Container(
          width: 32,
          height: 32,
          decoration: BoxDecoration(
            color: container,
            borderRadius: BorderRadius.circular(AppRadius.md),
          ),
          child: Icon(icon, size: 18, color: accent),
        ),
        const SizedBox(width: 10),
        Flexible(
          child: Text(
            title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ),
      ],
    );
  }
}

/// Centers page content within a readable max width on desktop while staying
/// full width on mobile. Uses [LayoutBuilder] so bounded heights propagate
/// cleanly to `Column` + `Expanded` and `TabBarView` layouts.
class PageContainer extends StatelessWidget {
  final Widget child;
  final double maxWidth;

  const PageContainer({
    super.key,
    required this.child,
    this.maxWidth = 1080,
  });

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final effectiveWidth = constraints.maxWidth.isFinite
            ? math.min(constraints.maxWidth, maxWidth)
            : maxWidth;
        final effectiveHeight =
            constraints.hasBoundedHeight ? constraints.maxHeight : null;

        return Align(
          alignment: AlignmentDirectional.topCenter,
          child: SizedBox(
            width: effectiveWidth,
            height: effectiveHeight,
            child: child,
          ),
        );
      },
    );
  }
}
