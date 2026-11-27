import 'package:material_ui/material_ui.dart';
import '../../../../app/app_theme.dart';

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
    return Dialog(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      child: Container(
        constraints: const BoxConstraints(maxWidth: 360),
        padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: AppTheme.amberWarning.withValues(alpha: 0.12),
                shape: BoxShape.circle,
              ),
              child: const Icon(
                Icons.lock_rounded,
                color: AppTheme.amberWarning,
                size: 28,
              ),
            ),
            const SizedBox(height: 16),
            Text(
              widget.title,
              style: const TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.bold,
                color: AppTheme.slatePrimary,
              ),
              textAlign: TextAlign.center,
            ),
            if (widget.prompt != null) ...[
              const SizedBox(height: 8),
              Text(
                widget.prompt!,
                style: TextStyle(
                  fontSize: 13,
                  color: Colors.grey.shade600,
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
                    color: isFilled ? AppTheme.slatePrimary : Colors.transparent,
                    border: Border.all(
                      color: isFilled ? AppTheme.slatePrimary : Colors.grey.shade400,
                      width: 2,
                    ),
                  ),
                );
              }),
            ),
            const SizedBox(height: 28),

            // Keypad
            _buildKeypad(),
          ],
        ),
      ),
    );
  }

  Widget _buildKeypad() {
    return Column(
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceEvenly,
          children: [
            _buildDigitBtn('1'),
            _buildDigitBtn('2'),
            _buildDigitBtn('3'),
          ],
        ),
        const SizedBox(height: 12),
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceEvenly,
          children: [
            _buildDigitBtn('4'),
            _buildDigitBtn('5'),
            _buildDigitBtn('6'),
          ],
        ),
        const SizedBox(height: 12),
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceEvenly,
          children: [
            _buildDigitBtn('7'),
            _buildDigitBtn('8'),
            _buildDigitBtn('9'),
          ],
        ),
        const SizedBox(height: 12),
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceEvenly,
          children: [
            _buildActionBtn(
              label: 'إلغاء',
              onTap: () => Navigator.of(context).pop(null),
              textColor: Colors.grey.shade700,
            ),
            _buildDigitBtn('0'),
            _buildActionBtn(
              icon: Icons.backspace_outlined,
              onTap: _onDeletePressed,
              textColor: Colors.grey.shade700,
            ),
          ],
        ),
      ],
    );
  }

  Widget _buildDigitBtn(String digit) {
    return SizedBox(
      width: 68,
      height: 60,
      child: OutlinedButton(
        key: Key('pin_key_$digit'),
        onPressed: () => _onDigitPressed(digit),
        style: OutlinedButton.styleFrom(
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
          side: BorderSide(color: Colors.grey.shade300),
          padding: EdgeInsets.zero,
        ),
        child: Text(
          digit,
          style: const TextStyle(
            fontSize: 22,
            fontWeight: FontWeight.bold,
            color: AppTheme.slatePrimary,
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
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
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
