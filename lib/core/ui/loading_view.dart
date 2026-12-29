import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../app/app_strings.dart';
import '../design/app_colors.dart';
import '../design/design_tokens.dart';

/// Skeleton placeholder shown while content loads — communicates the
/// layout of what's coming instead of a bare spinner.
///
/// Announces loading once to screen readers and suppresses decorative shimmer
/// blocks from the semantics tree. Pass [revealDelay] (for example 250 ms) to
/// avoid flashing placeholders during fast local queries.
class LoadingView extends StatefulWidget {
  /// Number of skeleton cards to draw.
  final int items;

  /// True renders a responsive KPI-grid skeleton; false renders list cards.
  final bool gridStyle;

  /// Optional delay before rendering skeleton boxes. Defaults to zero so
  /// synchronous callers and tests remain immediate.
  final Duration revealDelay;

  const LoadingView({
    super.key,
    this.items = 6,
    this.gridStyle = false,
    this.revealDelay = Duration.zero,
  });

  @override
  State<LoadingView> createState() => _LoadingViewState();
}

class _LoadingViewState extends State<LoadingView> {
  Timer? _delayTimer;
  late bool _visible;

  @override
  void initState() {
    super.initState();
    _visible = widget.revealDelay <= Duration.zero;
    if (!_visible) {
      _delayTimer = Timer(widget.revealDelay, () {
        if (mounted) {
          setState(() => _visible = true);
        }
      });
    }
  }

  @override
  void dispose() {
    _delayTimer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final semantic = AppSemanticColors.of(context);
    final base = semantic.innerTile;

    Widget buildSkeleton() {
      Widget item() => Container(
        padding: const EdgeInsets.all(AppSpacing.lg),
        decoration: BoxDecoration(
          color: semantic.cardBackground,
          borderRadius: BorderRadius.circular(AppRadius.lg),
          border: Border.all(color: semantic.cardBorder),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                SkeletonBox(
                  width: 36,
                  height: 36,
                  radius: AppRadius.md,
                  color: base,
                ),
                const SizedBox(width: AppSpacing.md),
                Expanded(
                  child: SkeletonBox(width: 140, height: 13, color: base),
                ),
              ],
            ),
            const SizedBox(height: AppSpacing.md),
            SkeletonBox(width: double.infinity, height: 11, color: base),
            const SizedBox(height: AppSpacing.sm),
            Align(
              alignment: AlignmentDirectional.centerEnd,
              child: FractionallySizedBox(
                widthFactor: 0.55,
                child: SkeletonBox(
                  width: double.infinity,
                  height: 11,
                  color: base,
                ),
              ),
            ),
          ],
        ),
      );

      if (widget.gridStyle) {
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
          itemCount: widget.items,
          itemBuilder: (context, index) => item(),
        );
      }

      return ListView.separated(
        padding: const EdgeInsets.all(AppSpacing.lg),
        shrinkWrap: true,
        physics: const NeverScrollableScrollPhysics(),
        itemCount: widget.items,
        separatorBuilder: (context, index) => const SizedBox(height: 10),
        itemBuilder: (context, index) => item(),
      );
    }

    return Semantics(
      container: true,
      liveRegion: true,
      label: context.tr('جارٍ تحميل البيانات', 'Loading data'),
      child: ExcludeSemantics(
        child: _visible ? buildSkeleton() : const SizedBox(height: 120),
      ),
    );
  }
}

/// A single pulsing skeleton block that pauses cleanly under reduced motion.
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

class _SkeletonBoxState extends State<SkeletonBox>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 900),
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final reduceMotion = MediaQuery.of(context).disableAnimations;
    if (reduceMotion) {
      if (_controller.isAnimating) {
        _controller.stop();
      }
    } else if (!_controller.isAnimating) {
      _controller.repeat(reverse: true);
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (MediaQuery.of(context).disableAnimations) {
      return _shape(widget.color.withValues(alpha: 0.6));
    }
    return AnimatedBuilder(
      animation: _controller,
      builder: (context, _) {
        final t = Curves.easeInOut.transform(_controller.value);
        return _shape(widget.color.withValues(alpha: 0.38 + 0.34 * t));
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
