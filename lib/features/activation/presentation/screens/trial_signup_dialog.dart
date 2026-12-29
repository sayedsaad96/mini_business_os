import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../app/app_strings.dart';
import '../../data/services/commercial_client.dart';

/// Returns an activation code only after phone verification and provisioning.
class TrialSignupDialog extends StatefulWidget {
  const TrialSignupDialog({
    super.key,
    required this.client,
    required this.recovery,
  });

  final CommercialClient client;
  final bool recovery;

  @override
  State<TrialSignupDialog> createState() => _TrialSignupDialogState();
}

class _TrialSignupDialogState extends State<TrialSignupDialog> {
  final _phone = TextEditingController();
  final _otp = TextEditingController();
  final _name = TextEditingController();
  final _branch = TextEditingController();
  Timer? _timer;
  DateTime? _resendAt;
  String? _sentPhone;
  String? _message;
  bool _busy = false;

  int get _seconds {
    final remaining = _resendAt?.difference(DateTime.now()).inMilliseconds ?? 0;
    return remaining > 0 ? (remaining / 1000).ceil() : 0;
  }

  @override
  void dispose() {
    _timer?.cancel();
    _phone.dispose();
    _otp.dispose();
    _name.dispose();
    _branch.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    if (_busy || _seconds > 0) return;
    final phone = _phone.text.trim();
    if (!RegExp(r'^\+[1-9]\d{7,14}$').hasMatch(phone)) {
      setState(
        () => _message = context.tr(
          'أدخل الهاتف بالصيغة الدولية، مثل +201234567890.',
          'Enter a phone number in international format, for example +201234567890.',
        ),
      );
      return;
    }
    setState(() {
      _busy = true;
      _message = null;
    });
    try {
      await widget.client.sendCode(phone, recovery: widget.recovery);
      if (!mounted) return;
      setState(() {
        _sentPhone = phone;
        _resendAt = DateTime.now().add(const Duration(seconds: 60));
        _otp.clear();
      });
      _timer?.cancel();
      _timer = Timer.periodic(const Duration(seconds: 1), (timer) {
        if (!mounted) return;
        setState(() {});
        if (_seconds == 0) timer.cancel();
      });
    } catch (_) {
      if (mounted) {
        setState(
          () => _message = context.tr(
            'تعذر إرسال الرمز. تحقق من الاتصال وحاول مرة أخرى.',
            'Could not send the code. Check your connection and try again.',
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _verify() async {
    if (_busy || _sentPhone == null) return;
    final otp = _otp.text.trim();
    final name = _name.text.trim();
    final branch = _branch.text.trim();
    if (!RegExp(r'^\d{6}$').hasMatch(otp)) {
      setState(
        () => _message = context.tr(
          'أدخل رمز التحقق المكون من 6 أرقام.',
          'Enter the 6-digit verification code.',
        ),
      );
      return;
    }
    if (!widget.recovery && (name.isEmpty || branch.isEmpty)) {
      setState(
        () => _message = context.tr(
          'أدخل اسم النشاط والفرع.',
          'Enter the business and branch names.',
        ),
      );
      return;
    }
    setState(() {
      _busy = true;
      _message = null;
    });
    try {
      final verified = await widget.client.verifyPhone(_sentPhone!, otp);
      final token = verified['access_token'];
      if (token is! String || token.isEmpty) throw const FormatException();
      final result = await widget.client.provision(
        token,
        name,
        branch,
        recovery: widget.recovery,
      );
      if (!mounted) return;
      _otp.clear();
      if (result['not_found'] == true) {
        setState(
          () => _message = context.tr(
            'لم يُعثر على حساب لهذا الهاتف. يمكنك بدء تجربة أو التواصل مع الدعم.',
            'No account was found for this phone. You can start a trial or contact support.',
          ),
        );
      } else if (result['existing'] == true) {
        final code = result['merchant_code'];
        setState(
          () => _message = context.tr(
            'الحساب مسجل وله جهاز تشغيلي بالفعل. تواصل مع الدعم لاستعادة الوصول دون استبدال الجهاز. رمز التاجر: ${code is String ? code : '—'}',
            'This account already has a registered operational device. Contact support to restore access without replacing it. Merchant code: ${code is String ? code : '—'}',
          ),
        );
      } else {
        final code = result['code'];
        if (code is! String || code.trim().isEmpty) {
          throw const FormatException();
        }
        Navigator.of(context).pop(code);
      }
    } catch (_) {
      if (mounted) {
        setState(
          () => _message = context.tr(
            'تعذر التحقق أو إكمال الطلب. تحقق من الرمز والاتصال وحاول مجددًا.',
            'Verification or provisioning failed. Check the code and connection and try again.',
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final tr = context.l10n;
    return AlertDialog(
      title: Text(
        widget.recovery
            ? tr.tr('استرجع حسابي', 'Recover my account')
            : tr.tr('ابدأ تجربة مجانية', 'Start a free trial'),
      ),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              tr.tr(
                'سنرسل رمز تحقق إلى هاتفك. أدخل الرقم بالصيغة الدولية.',
                'We will send a verification code to your phone. Use international format.',
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              key: const Key('trial-phone'),
              controller: _phone,
              enabled: !_busy && _sentPhone == null,
              keyboardType: TextInputType.phone,
              textDirection: TextDirection.ltr,
              decoration: InputDecoration(
                labelText: tr.tr('رقم الهاتف', 'Phone number'),
                hintText: '+201234567890',
              ),
            ),
            if (!widget.recovery) ...[
              TextField(
                key: const Key('trial-business'),
                controller: _name,
                enabled: !_busy,
                maxLength: 150,
                decoration: InputDecoration(
                  labelText: tr.tr('اسم النشاط', 'Business name'),
                ),
              ),
              TextField(
                key: const Key('trial-branch'),
                controller: _branch,
                enabled: !_busy,
                maxLength: 120,
                decoration: InputDecoration(
                  labelText: tr.tr('اسم الفرع', 'Branch name'),
                ),
              ),
            ],
            if (_sentPhone != null)
              TextField(
                key: const Key('trial-otp'),
                controller: _otp,
                enabled: !_busy,
                keyboardType: TextInputType.number,
                textDirection: TextDirection.ltr,
                inputFormatters: [
                  FilteringTextInputFormatter.digitsOnly,
                  LengthLimitingTextInputFormatter(6),
                ],
                decoration: InputDecoration(
                  labelText: tr.tr('رمز التحقق', 'Verification code'),
                ),
              ),
            if (_message != null)
              Padding(
                padding: const EdgeInsets.only(top: 12),
                child: Text(_message!, key: const Key('trial-message')),
              ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: _busy ? null : () => Navigator.of(context).pop(),
          child: Text(tr.tr('إغلاق', 'Close')),
        ),
        TextButton(
          key: const Key('trial-send'),
          onPressed: _busy || _seconds > 0 ? null : _send,
          child: Text(
            _seconds > 0
                ? tr.tr(
                    'إعادة الإرسال بعد $_seconds ث',
                    'Resend in ${_seconds}s',
                  )
                : (_sentPhone == null
                      ? tr.tr('إرسال الرمز', 'Send code')
                      : tr.tr('إعادة الإرسال', 'Resend code')),
          ),
        ),
        if (_sentPhone != null)
          FilledButton(
            key: const Key('trial-verify'),
            onPressed: _busy ? null : _verify,
            child: Text(tr.tr('تحقق ومتابعة', 'Verify and continue')),
          ),
      ],
    );
  }
}
