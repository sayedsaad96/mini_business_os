import 'package:material_ui/material_ui.dart';

import '../../../../core/design/app_colors.dart';
import '../../../../core/design/app_icons.dart';
import '../../../../core/design/app_tone.dart';

Future<String?> showOwnerPinConfirmDialog(
  BuildContext context, {
  String title = 'تأكيد برمز المالك',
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
  final String title;
  final String? prompt;

  const OwnerPinConfirmDialog({
    super.key,
    this.title = 'تأكيد برمز المالك',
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

  @override
  Widget build(BuildContext context) {
    final semantic = AppSemanticColors.of(context);
    final (accent, container) = AppTone.warning.resolveColors(context);

    return Dialog(
      child: Container(
        constraints: const BoxConstraints(maxWidth: 360),
        padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 24),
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
            const SizedBox(height: 16),
            Text(
              widget.title,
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
            const SizedBox(height: 24),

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
                    color: isFilled ? semantic.textPrimary : Colors.transparent,
                    border: Border.all(
                      color: isFilled ? semantic.textPrimary : semantic.textFaint,
                      width: 2,
                    ),
                  ),
                );
              }),
            ),
            const SizedBox(height: 28),

            // Keypad
            _buildKeypad(semantic),
          ],
        ),
      ),
    );
  }

  Widget _buildKeypad(AppSemanticColors semantic) {
    return Column(
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceEvenly,
          children: [
            _buildDigitBtn('1', semantic),
            _buildDigitBtn('2', semantic),
            _buildDigitBtn('3', semantic),
          ],
        ),
        const SizedBox(height: 12),
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceEvenly,
          children: [
            _buildDigitBtn('4', semantic),
            _buildDigitBtn('5', semantic),
            _buildDigitBtn('6', semantic),
          ],
        ),
        const SizedBox(height: 12),
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceEvenly,
          children: [
            _buildDigitBtn('7', semantic),
            _buildDigitBtn('8', semantic),
            _buildDigitBtn('9', semantic),
          ],
        ),
        const SizedBox(height: 12),
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceEvenly,
          children: [
            _buildActionBtn(
              label: 'إلغاء',
              onTap: () => Navigator.of(context).pop(null),
              textColor: semantic.textSecondary,
            ),
            _buildDigitBtn('0', semantic),
            _buildActionBtn(
              icon: AppIcons.backspace,
              onTap: _onDeletePressed,
              textColor: semantic.textSecondary,
            ),
          ],
        ),
      ],
    );
  }

  Widget _buildDigitBtn(String digit, AppSemanticColors semantic) {
    return SizedBox(
      width: 68,
      height: 60,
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
  }) {
    return SizedBox(
      width: 68,
      height: 60,
      child: TextButton(
        onPressed: onTap,
        style: TextButton.styleFrom(
          padding: EdgeInsets.zero,
        ),
        child: label != null
            ? Text(
                label,
                style: TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                  color: textColor,
                ),
              )
            : Icon(icon, color: textColor, size: 22),
      ),
    );
  }
}
