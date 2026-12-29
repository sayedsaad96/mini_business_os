import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../design/app_colors.dart';
import '../design/design_tokens.dart';

/// Adds subtle press feedback (scale ~0.985), click cursor, keyboard focus
/// and activation (Enter/Space), hover highlight, and button semantics to any
/// interactive tile or card.
///
/// Null [onTap] means disabled: no gesture, no focus stop, no activation.
class Pressable extends StatefulWidget {
  final Widget child;
  final VoidCallback? onTap;
  final double pressedScale;
  final BorderRadius? borderRadius;
  final String? semanticLabel;

  const Pressable({
    super.key,
    required this.child,
    this.onTap,
    this.pressedScale = 0.985,
    this.borderRadius,
    this.semanticLabel,
  });

  @override
  State<Pressable> createState() => _PressableState();
}

class _PressableState extends State<Pressable> {
  bool _pressed = false;
  bool _focused = false;
  bool _hovered = false;

  static const Map<ShortcutActivator, Intent> _shortcuts = {
    SingleActivator(LogicalKeyboardKey.enter): ActivateIntent(),
    SingleActivator(LogicalKeyboardKey.space): ActivateIntent(),
  };

  @override
  Widget build(BuildContext context) {
    final onTap = widget.onTap;
    if (onTap == null) {
      return widget.child;
    }

    final semantic = AppSemanticColors.of(context);
    final reduceMotion = MediaQuery.of(context).disableAnimations;
    final effectiveRadius =
        widget.borderRadius ?? BorderRadius.circular(AppRadius.lg);

    final scaledChild = AnimatedScale(
      scale: _pressed && !reduceMotion ? widget.pressedScale : 1.0,
      duration: AppDurations.fast,
      curve: AppCurves.enter,
      child: widget.child,
    );

    final withRing = Stack(
      fit: StackFit.passthrough,
      children: [
        scaledChild,
        if (_focused || _hovered)
          Positioned.fill(
            child: IgnorePointer(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  borderRadius: effectiveRadius,
                  border: Border.all(
                    color: _focused
                        ? semantic.success
                        : semantic.success.withValues(alpha: 0.35),
                    width: _focused ? 2.2 : 1.0,
                  ),
                ),
              ),
            ),
          ),
      ],
    );

    return Semantics(
      button: true,
      enabled: true,
      label: widget.semanticLabel,
      child: FocusableActionDetector(
        enabled: true,
        mouseCursor: SystemMouseCursors.click,
        shortcuts: _shortcuts,
        actions: {
          ActivateIntent: CallbackAction<ActivateIntent>(
            onInvoke: (_) {
              widget.onTap?.call();
              return null;
            },
          ),
        },
        onShowFocusHighlight: (value) {
          if (_focused != value) setState(() => _focused = value);
        },
        onShowHoverHighlight: (value) {
          if (_hovered != value) setState(() => _hovered = value);
        },
        child: GestureDetector(
          onTapDown: (_) => setState(() => _pressed = true),
          onTapUp: (_) => setState(() => _pressed = false),
          onTapCancel: () => setState(() => _pressed = false),
          onTap: onTap,
          behavior: HitTestBehavior.opaque,
          child: withRing,
        ),
      ),
    );
  }
}
