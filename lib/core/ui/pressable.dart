import 'package:material_ui/material_ui.dart';

import '../design/design_tokens.dart';

/// Adds subtle press feedback (scale ~0.97) to any custom tile.
///
/// Use for bordered cards and grid tiles that don't already use InkWell.
/// Null [onTap] means disabled: no gesture, no scale.
class Pressable extends StatefulWidget {
  final Widget child;
  final VoidCallback? onTap;
  final double pressedScale;

  const Pressable({
    super.key,
    required this.child,
    this.onTap,
    this.pressedScale = 0.97,
  });

  @override
  State<Pressable> createState() => _PressableState();
}

class _PressableState extends State<Pressable> {
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    final enabled = widget.onTap != null;
    final reduceMotion = MediaQuery.of(context).disableAnimations;

    return GestureDetector(
      onTapDown: enabled ? (_) => setState(() => _pressed = true) : null,
      onTapUp: enabled ? (_) => setState(() => _pressed = false) : null,
      onTapCancel: enabled ? () => setState(() => _pressed = false) : null,
      onTap: widget.onTap,
      behavior: HitTestBehavior.opaque,
      child: AnimatedScale(
        scale: _pressed && enabled && !reduceMotion ? widget.pressedScale : 1.0,
        duration: AppDurations.fast,
        curve: AppCurves.enter,
        child: widget.child,
      ),
    );
  }
}
