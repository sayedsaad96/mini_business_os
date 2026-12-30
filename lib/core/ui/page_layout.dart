import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../design/app_tone.dart';
import '../design/design_tokens.dart';

/// Reserves space for primary list actions so they never obscure a record.
class ListPageAction extends StatelessWidget {
  const ListPageAction({super.key, required this.icon, required this.label, required this.onPressed});

  final Widget icon;
  final Widget label;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    if (MediaQuery.viewInsetsOf(context).bottom > 0) return const SizedBox.shrink();
    return SafeArea(
      top: false,
      minimum: const EdgeInsets.symmetric(horizontal: AppSpacing.lg, vertical: AppSpacing.sm),
      child: Align(
        heightFactor: 1,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 480),
          child: SizedBox(
            width: double.infinity,
            child: FilledButton.icon(icon: icon, label: label, onPressed: onPressed),
          ),
        ),
      ),
    );
  }
}

/// Groups related fields without squeezing their labels on compact layouts.
/// Keeping the same children under Wrap preserves focus and edits on resize.
class AdaptiveFormRow extends StatelessWidget {
  const AdaptiveFormRow({super.key, required this.children, this.minFieldWidth = 210})
    : assert(minFieldWidth > 0);

  final List<Widget> children;
  final double minFieldWidth;

  @override
  Widget build(BuildContext context) {
    if (children.isEmpty) return const SizedBox.shrink();
    const gap = AppSpacing.md;
    final scale = MediaQuery.textScalerOf(context).scale(14) / 14;
    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth;
        final cell = (width - gap * (children.length - 1)) / children.length;
        final stack = cell < minFieldWidth * math.max(1, scale);
        return Wrap(
          spacing: gap,
          runSpacing: gap,
          children: [for (final child in children) SizedBox(width: stack ? width : cell, child: child)],
        );
      },
    );
  }
}

/// Puts a record's balance or actions below its details when space is tight.
class AdaptiveDetails extends StatelessWidget {
  const AdaptiveDetails({super.key, required this.details, required this.trailing});

  final Widget details;
  final Widget trailing;

  @override
  Widget build(BuildContext context) {
    final scale = MediaQuery.textScalerOf(context).scale(14) / 14;
    return LayoutBuilder(
      builder: (context, constraints) {
        if (constraints.maxWidth < 360 * scale) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              details,
              const SizedBox(height: AppSpacing.sm),
              trailing,
            ],
          );
        }
        return Row(
          children: [
            Expanded(flex: 3, child: details),
            const SizedBox(width: AppSpacing.md),
            Flexible(
              flex: 2,
              child: Align(alignment: AlignmentDirectional.centerEnd, child: trailing),
            ),
          ],
        );
      },
    );
  }
}

/// Consistent AppBar title with a small tinted rounded icon tile and
/// a wrapping title when toolbar actions leave little room.
class AppBarTitle extends StatelessWidget {
  final IconData icon;
  final String title;
  final String? compactTitle;
  final AppTone tone;

  const AppBarTitle({
    super.key,
    required this.icon,
    required this.title,
    this.compactTitle,
    this.tone = AppTone.success,
  });

  @override
  Widget build(BuildContext context) {
    final (accent, container) = tone.resolveColors(context);

    return LayoutBuilder(
      builder: (context, constraints) {
        final compact =
            constraints.maxWidth < 260 ||
            (compactTitle != null &&
                constraints.maxWidth < 260 * MediaQuery.textScalerOf(context).scale(16) / 16);
        return Tooltip(
          message: title,
          excludeFromSemantics: true,
          child: Row(
            children: [
              if (!compact) ...[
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
              ],
              Flexible(
                child: Text(
                  compact ? compactTitle ?? title : title,
                  semanticsLabel: title,
                  maxLines: compact ? 2 : 1,
                  style: compact ? const TextStyle(fontSize: 16, height: 1.15) : null,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

/// Centers page content within a readable max width on desktop while staying
/// full width on mobile. Uses [LayoutBuilder] so bounded heights propagate
/// cleanly to `Column` + `Expanded` and `TabBarView` layouts.
class PageContainer extends StatelessWidget {
  final Widget child;
  final double maxWidth;

  const PageContainer({super.key, required this.child, this.maxWidth = 1080});

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final effectiveWidth = constraints.maxWidth.isFinite
            ? math.min(constraints.maxWidth, maxWidth)
            : maxWidth;
        final effectiveHeight = constraints.hasBoundedHeight ? constraints.maxHeight : null;

        final theme = Theme.of(context);
        final inputTheme = theme.inputDecorationTheme;
        final scaledSize = MediaQuery.textScalerOf(context).scale(14);
        final compact = effectiveWidth < 500 * scaledSize / 14;

        return Align(
          alignment: AlignmentDirectional.topCenter,
          child: SizedBox(
            width: effectiveWidth,
            height: effectiveHeight,
            child: Theme(
              data: compact
                  ? theme.copyWith(
                      inputDecorationTheme: inputTheme.copyWith(
                        floatingLabelBehavior: FloatingLabelBehavior.always,
                        hintMaxLines: 2,
                      ),
                    )
                  : theme,
              child: child,
            ),
          ),
        );
      },
    );
  }
}
