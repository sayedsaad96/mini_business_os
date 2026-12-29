import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../app/app_strings.dart';
import '../../../../core/design/app_colors.dart';
import '../../../../core/design/app_icons.dart';
import '../../../../core/design/app_tone.dart';

Future<String?> showOwnerPinConfirmDialog(
  BuildContext context, {
  String? title,
  String? prompt,
}) {
  return showDialog<String>(
    context: context,
    barrierDismissible: false,
    builder: (context) => OwnerPinConfirmDialog(
      title: title,
      prompt: prompt,
    ),
  );
}

class OwnerPinConfirmDialog extends StatefulWidget {
  final String? title;
  final String? prompt;

  const OwnerPinConfirmDialog({
    super.key,
    this.title,
    this.prompt,
  });

  @override
  State<OwnerPinConfirmDialog> createState() => _OwnerPinConfirmDialogState();
}

class _OwnerPinConfirmDialogState extends State<OwnerPinConfirmDialog> {
  String _enteredPin = '';

  void _onDigitPressed(String digit) {
    if (_enteredPin.length < 4) {
      final newPin = '$_enteredPin$digit';
      setState(() {
        _enteredPin = newPin;
      });

      if (newPin.length == 4) {
        Future.delayed(const Duration(milliseconds: 100), () {
          if (mounted) {
            Navigator.of(context).pop(newPin);
          }
        });
      }
    }
  }

  void _onDeletePressed() {
    if (_enteredPin.isNotEmpty) {
      setState(() {
        _enteredPin = _enteredPin.substring(0, _enteredPin.length - 1);
      });
    }
  }

  String? _digitFromKey(LogicalKeyboardKey key) {
    if (key == LogicalKeyboardKey.digit0 || key == LogicalKeyboardKey.numpad0) return '0';
    if (key == LogicalKeyboardKey.digit1 || key == LogicalKeyboardKey.numpad1) return '1';
    if (key == LogicalKeyboardKey.digit2 || key == LogicalKeyboardKey.numpad2) return '2';
    if (key == LogicalKeyboardKey.digit3 || key == LogicalKeyboardKey.numpad3) return '3';
    if (key == LogicalKeyboardKey.digit4 || key == LogicalKeyboardKey.numpad4) return '4';
    if (key == LogicalKeyboardKey.digit5 || key == LogicalKeyboardKey.numpad5) return '5';
    if (key == LogicalKeyboardKey.digit6 || key == LogicalKeyboardKey.numpad6) return '6';
    if (key == LogicalKeyboardKey.digit7 || key == LogicalKeyboardKey.numpad7) return '7';
    if (key == LogicalKeyboardKey.digit8 || key == LogicalKeyboardKey.numpad8) return '8';
    if (key == LogicalKeyboardKey.digit9 || key == LogicalKeyboardKey.numpad9) return '9';
    return null;
  }

  KeyEventResult _handleKeyEvent(FocusNode _, KeyEvent event) {
    if (event is! KeyDownEvent) return KeyEventResult.ignored;
    if (event.logicalKey == LogicalKeyboardKey.escape) {
      Navigator.of(context).pop(null);
      return KeyEventResult.handled;
    }
    if (event.logicalKey == LogicalKeyboardKey.backspace) {
      _onDeletePressed();
      return KeyEventResult.handled;
    }
    final digit = _digitFromKey(event.logicalKey);
    if (digit != null) {
      _onDigitPressed(digit);
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  @override
  Widget build(BuildContext context) {
    final semantic = AppSemanticColors.of(context);
    final (accent, container) = AppTone.warning.resolveColors(context);

    return Focus(
      autofocus: true,
      onKeyEvent: _handleKeyEvent,
      child: Dialog(
        insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 20),
        child: SingleChildScrollView(
          child: Container(
            constraints: const BoxConstraints(maxWidth: 360),
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 22),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: container,
                    shape: BoxShape.circle,
                  ),
                  child: Icon(
                    AppIcons.lock,
                    color: accent,
                    size: 28,
                  ),
                ),
                const SizedBox(height: 14),
                Text(
                  widget.title ??
                      context.tr('تأكيد برمز المالك', 'Confirm with Owner PIN'),
                  style: TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.bold,
                    color: semantic.textPrimary,
                  ),
                  textAlign: TextAlign.center,
                ),
                if (widget.prompt != null) ...[
                  const SizedBox(height: 8),
                  Text(
                    widget.prompt!,
                    style: TextStyle(
                      fontSize: 13,
                      color: semantic.textSecondary,
                    ),
                    textAlign: TextAlign.center,
                  ),
                ],
                const SizedBox(height: 20),

                // PIN Indicator Dots
                Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: List.generate(4, (index) {
                    final isFilled = index < _enteredPin.length;
                    return Container(
                      margin: const EdgeInsets.symmetric(horizontal: 8),
                      width: 16,
                      height: 16,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: isFilled
                            ? semantic.textPrimary
                            : Colors.transparent,
                        border: Border.all(
                          color: isFilled
                              ? semantic.textPrimary
                              : semantic.textSecondary,
                          width: 2,
                        ),
                      ),
                    );
                  }),
                ),
                const SizedBox(height: 24),

                // Responsive Keypad
                _buildKeypad(semantic),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildKeypad(AppSemanticColors semantic) {
    final backspaceLabel = context.tr('مسح رقم', 'Backspace');
    return LayoutBuilder(
      builder: (context, constraints) {
        final buttonWidth = ((constraints.maxWidth - 24) / 3)
            .clamp(48.0, 68.0)
            .floorToDouble();
        return Column(
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceEvenly,
              children: [
                _buildDigitBtn('1', semantic, width: buttonWidth),
                _buildDigitBtn('2', semantic, width: buttonWidth),
                _buildDigitBtn('3', semantic, width: buttonWidth),
              ],
            ),
            const SizedBox(height: 10),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceEvenly,
              children: [
                _buildDigitBtn('4', semantic, width: buttonWidth),
                _buildDigitBtn('5', semantic, width: buttonWidth),
                _buildDigitBtn('6', semantic, width: buttonWidth),
              ],
            ),
            const SizedBox(height: 10),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceEvenly,
              children: [
                _buildDigitBtn('7', semantic, width: buttonWidth),
                _buildDigitBtn('8', semantic, width: buttonWidth),
                _buildDigitBtn('9', semantic, width: buttonWidth),
              ],
            ),
            const SizedBox(height: 10),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceEvenly,
              children: [
                _buildActionBtn(
                  label: context.l10n.cancel,
                  onTap: () => Navigator.of(context).pop(null),
                  textColor: semantic.textSecondary,
                  width: buttonWidth,
                ),
                _buildDigitBtn('0', semantic, width: buttonWidth),
                SizedBox(
                  width: buttonWidth,
                  height: 52,
                  child: IconButton(
                    tooltip: backspaceLabel,
                    icon: Icon(
                      AppIcons.backspace,
                      color: semantic.textSecondary,
                      size: 22,
                    ),
                    onPressed: _onDeletePressed,
                  ),
                ),
              ],
            ),
          ],
        );
      },
    );
  }

  Widget _buildDigitBtn(
    String digit,
    AppSemanticColors semantic, {
    required double width,
  }) {
    return SizedBox(
      width: width,
      height: 52,
      child: OutlinedButton(
        key: Key('pin_key_$digit'),
        onPressed: () => _onDigitPressed(digit),
        style: OutlinedButton.styleFrom(
          padding: EdgeInsets.zero,
        ),
        child: Text(
          digit,
          style: TextStyle(
            fontSize: 22,
            fontWeight: FontWeight.bold,
            color: semantic.textPrimary,
          ),
        ),
      ),
    );
  }

  Widget _buildActionBtn({
    String? label,
    IconData? icon,
    required VoidCallback onTap,
    required Color textColor,
    required double width,
  }) {
    return SizedBox(
      width: width,
      height: 52,
      child: TextButton(
        onPressed: onTap,
        style: TextButton.styleFrom(
          padding: EdgeInsets.zero,
        ),
        child: label != null
            ? Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 13.5,
                  fontWeight: FontWeight.w600,
                  color: textColor,
                ),
              )
            : Icon(icon, color: textColor, size: 22),
      ),
    );
  }
}
