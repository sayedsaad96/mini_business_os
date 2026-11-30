import 'package:material_ui/material_ui.dart';

import '../design/app_colors.dart';
import '../design/design_tokens.dart';

/// Skeleton placeholder shown while content loads — communicates the
/// layout of what's coming instead of a bare spinner.
class LoadingView extends StatelessWidget {
  /// Number of skeleton cards to draw.
  final int items;

  /// True renders a responsive KPI-grid skeleton; false renders list cards.
  final bool gridStyle;

  const LoadingView({super.key, this.items = 6, this.gridStyle = false});

  @override
  Widget build(BuildContext context) {
    final semantic = AppSemanticColors.of(context);
    final base = semantic.innerTile;

    Widget item() => Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: semantic.cardBackground,
            borderRadius: BorderRadius.circular(AppRadius.md),
            border: Border.all(color: semantic.cardBorder),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  SkeletonBox(
                    width: 38,
                    height: 38,
                    radius: AppRadius.sm,
                    color: base,
                  ),
                  const SizedBox(width: 12),
                  Expanded(child: SkeletonBox(width: 140, height: 14, color: base)),
                ],
              ),
              const SizedBox(height: 12),
              SkeletonBox(width: double.infinity, height: 12, color: base),
              const SizedBox(height: 8),
              Align(
                alignment: AlignmentDirectional.centerEnd,
                child: FractionallySizedBox(
                  widthFactor: 0.6,
                  child: SkeletonBox(width: double.infinity, height: 12, color: base),
                ),
              ),
            ],
          ),
        );

    if (gridStyle) {
      return GridView.builder(
        padding: const EdgeInsets.all(AppSpacing.lg),
        shrinkWrap: true,
        physics: const NeverScrollableScrollPhysics(),
        gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
          maxCrossAxisExtent: 240,
          mainAxisSpacing: 12,
          crossAxisSpacing: 12,
          mainAxisExtent: 124,
        ),
        itemCount: items,
        itemBuilder: (context, index) => item(),
      );
    }

    return ListView.separated(
      padding: const EdgeInsets.all(AppSpacing.lg),
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      itemCount: items,
      separatorBuilder: (context, index) => const SizedBox(height: 10),
      itemBuilder: (context, index) => item(),
    );
  }
}

/// A single pulsing skeleton block.
class SkeletonBox extends StatefulWidget {
  final double width;
  final double height;
  final double radius;
  final Color color;

  const SkeletonBox({
    super.key,
    required this.width,
    required this.height,
    required this.color,
    this.radius = AppRadius.sm,
  });

  @override
  State<SkeletonBox> createState() => _SkeletonBoxState();
}

class _SkeletonBoxState extends State<SkeletonBox> with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 900),
  )..repeat(reverse: true);

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (MediaQuery.of(context).disableAnimations) {
      _controller.stop();
      return _shape(widget.color.withValues(alpha: 0.6));
    }
    return AnimatedBuilder(
      animation: _controller,
      builder: (context, _) {
        final t = Curves.easeInOut.transform(_controller.value);
        return _shape(widget.color.withValues(alpha: 0.35 + 0.45 * t));
      },
    );
  }

  Widget _shape(Color color) => Container(
        width: widget.width,
        height: widget.height,
        decoration: BoxDecoration(
          color: color,
          borderRadius: BorderRadius.circular(widget.radius),
        ),
      );
}
