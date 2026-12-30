import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../../app/app_strings.dart';
import '../../../../core/design/app_colors.dart';
import '../../../../core/design/app_icons.dart';
import '../../../../core/di/injection.dart';
import '../../../../core/ui/app_snack_bar.dart';
import '../../domain/models/user_profile.dart';
import '../../domain/repositories/staff_repository.dart';
import '../cubit/staff_auth_cubit.dart';

class StaffSwitchDialog extends StatefulWidget {
  final String merchantId;
  final String? branchId;

  const StaffSwitchDialog({super.key, required this.merchantId, this.branchId});

  @override
  State<StaffSwitchDialog> createState() => _StaffSwitchDialogState();
}

class _StaffSwitchDialogState extends State<StaffSwitchDialog> {
  List<UserProfile> _staffList = [];
  bool _isLoading = true;
  bool _checking = false;
  UserProfile? _selectedUser;
  String _enteredPin = '';
  String? _errorMessage;

  @override
  void initState() {
    super.initState();
    _loadStaff();
  }

  StaffAuthCubit _getCubit() {
    try {
      return context.read<StaffAuthCubit>();
    } catch (_) {
      return getIt<StaffAuthCubit>();
    }
  }

  Future<void> _loadStaff() async {
    try {
      final repo = getIt<StaffRepository>();
      final list = await repo.getStaffMembers(
        merchantId: widget.merchantId,
        branchId: widget.branchId,
      );
      if (!mounted) return;
      setState(() {
        _staffList = list
            .where(
              (user) =>
                  widget.branchId != null &&
                  (user.branchIds.isNotEmpty
                      ? user.branchIds.contains(widget.branchId)
                      : user.branchId == widget.branchId),
            )
            .toList();
        _isLoading = false;
        final current = _getCubit().state.activeUser;
        _selectedUser =
            _staffList.where((u) => u.id == current?.id).firstOrNull ??
            (_staffList.isNotEmpty ? _staffList.first : null);
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _isLoading = false;
        _errorMessage = context.tr(
          'تعذر تحميل الموظفين',
          'Unable to load staff',
        );
      });
    }
  }

  void _onKeyTap(String digit) {
    if (!_checking && _enteredPin.length < 4) {
      setState(() {
        _enteredPin += digit;
        _errorMessage = null;
      });

      if (_enteredPin.length == 4) {
        _submitPin();
      }
    }
  }

  void _onBackspace() {
    if (!_checking && _enteredPin.isNotEmpty) {
      setState(() {
        _enteredPin = _enteredPin.substring(0, _enteredPin.length - 1);
        _errorMessage = null;
      });
    }
  }

  Future<void> _submitPin() async {
    if (_selectedUser == null || _checking) return;
    setState(() => _checking = true);
    final cubit = _getCubit();
    final selected = _selectedUser!;
    final enteredPin = _enteredPin;
    final success = await cubit.switchUser(selected.id, enteredPin);
    if (!mounted) return;
    setState(() => _checking = false);
    if (success) {
      if (selected.mustChangePin) {
        final changed = await _promptForcedPinChange(selected, enteredPin);
        if (!mounted) return;
        if (!changed) {
          cubit.lockSession();
          setState(() {
            _enteredPin = '';
            _errorMessage = context.tr(
              'يلزم تغيير رمز PIN المؤقت قبل متابعة العمل',
              'You must change the temporary PIN before continuing',
            );
          });
          return;
        }
        final refreshed = await cubit.switchUser(selected.id, _enteredPin);
        if (!mounted || !refreshed) {
          cubit.lockSession();
          return;
        }
      }
      final roleName = selected.role.localizedName(context.isEnglish);
      Navigator.pop(context, true);
      showAppSnackBar(
        context,
        context.tr(
          'مرحباً ${selected.name} ($roleName)',
          'Welcome ${selected.name} ($roleName)',
        ),
        type: AppSnackBarType.success,
      );
    } else {
      setState(() {
        _enteredPin = '';
        _errorMessage =
            cubit.state.errorMessage ??
            context.tr('تعذر تسجيل الدخول', 'Unable to sign in');
      });
    }
  }

  Future<bool> _promptForcedPinChange(
    UserProfile user,
    String temporaryPin,
  ) async {
    final newPinCtrl = TextEditingController();
    final confirmPinCtrl = TextEditingController();
    final formKey = GlobalKey<FormState>();
    String? submitError;
    try {
      final result = await showDialog<bool>(
        context: context,
        barrierDismissible: false,
        builder: (dialogCtx) => StatefulBuilder(
          builder: (ctx, setDialogState) {
            final strings = ctx.l10n;
            return AlertDialog(
              title: Text(
                strings.tr('تغيير رمز PIN المؤقت', 'Change Temporary PIN'),
              ),
              content: Form(
                key: formKey,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      strings.tr(
                        'هذا الرمز مؤقت. اختر رمزاً جديداً من 4 أرقام قبل المتابعة.',
                        'This PIN is temporary. Choose a new 4-digit PIN before continuing.',
                      ),
                      style: const TextStyle(fontSize: 13),
                    ),
                    const SizedBox(height: 12),
                    TextFormField(
                      key: const Key('forced_new_pin'),
                      controller: newPinCtrl,
                      obscureText: true,
                      keyboardType: TextInputType.number,
                      maxLength: 4,
                      decoration: InputDecoration(
                        labelText: strings.tr('رمز PIN الجديد', 'New PIN'),
                      ),
                      validator: (value) {
                        final v = value?.trim() ?? '';
                        if (!RegExp(r'^\d{4}$').hasMatch(v) || v == '0000') {
                          return strings.tr(
                            'أدخل 4 أرقام صالحة (مختلفة عن 0000)',
                            'Enter 4 valid digits (other than 0000)',
                          );
                        }
                        if (v == temporaryPin) {
                          return strings.tr(
                            'اختر رمزاً مختلفاً عن الرمز المؤقت',
                            'Choose a PIN different from the temporary PIN',
                          );
                        }
                        return null;
                      },
                    ),
                    TextFormField(
                      key: const Key('forced_confirm_pin'),
                      controller: confirmPinCtrl,
                      obscureText: true,
                      keyboardType: TextInputType.number,
                      maxLength: 4,
                      decoration: InputDecoration(
                        labelText: strings.tr(
                          'تأكيد رمز PIN الجديد',
                          'Confirm New PIN',
                        ),
                      ),
                      validator: (value) =>
                          value?.trim() != newPinCtrl.text.trim()
                          ? strings.tr(
                              'الرمزان غير متطابقين',
                              'PINs do not match',
                            )
                          : null,
                    ),
                    if (submitError != null) ...[
                      const SizedBox(height: 8),
                      Text(
                        submitError!,
                        style: TextStyle(
                          color: AppSemanticColors.of(ctx).danger,
                          fontSize: 12,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(dialogCtx, false),
                  child: Text(strings.cancel),
                ),
                FilledButton(
                  key: const Key('forced_pin_submit'),
                  onPressed: () async {
                    if (!formKey.currentState!.validate()) return;
                    final chosen = newPinCtrl.text.trim();
                    try {
                      await getIt<StaffRepository>().changeOwnPin(
                        userId: user.id,
                        currentPin: temporaryPin,
                        newPin: chosen,
                      );
                      _enteredPin = chosen;
                      if (dialogCtx.mounted) Navigator.pop(dialogCtx, true);
                    } catch (e) {
                      setDialogState(() => submitError = '$e');
                    }
                  },
                  child: Text(strings.tr('حفظ والمتابعة', 'Save & Continue')),
                ),
              ],
            );
          },
        ),
      );
      return result == true;
    } finally {
      newPinCtrl.dispose();
      confirmPinCtrl.dispose();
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
      if (!_checking) {
        Navigator.pop(context);
      }
      return KeyEventResult.handled;
    }
    if (_selectedUser == null || _checking) {
      return KeyEventResult.ignored;
    }
    if (event.logicalKey == LogicalKeyboardKey.backspace) {
      _onBackspace();
      return KeyEventResult.handled;
    }
    final digit = _digitFromKey(event.logicalKey);
    if (digit != null) {
      _onKeyTap(digit);
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  @override
  Widget build(BuildContext context) {
    final semantic = AppSemanticColors.of(context);
    final strings = context.l10n;
    final cubit = _getCubit();
    final activeUser = cubit.state.activeUser;
    final isLocked = cubit.state.isLocked;

    return Focus(
      autofocus: true,
      onKeyEvent: _handleKeyEvent,
      child: Dialog(
        child: SizedBox(
          width: 380,
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Expanded(
                      child: Row(
                        children: [
                          Icon(
                            AppIcons.badge,
                            color: semantic.textPrimary,
                            size: 24,
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              strings.tr(
                                'تبديل الموظف النشط',
                                'Switch Active Staff',
                              ),
                              style: const TextStyle(
                                fontWeight: FontWeight.bold,
                                fontSize: 16,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      tooltip: strings.tr('إغلاق', 'Close'),
                      icon: const Icon(AppIcons.close, size: 20),
                      onPressed: _checking ? null : () => Navigator.pop(context),
                    ),
                  ],
                ),
                const Divider(height: 20),
                if (_isLoading)
                  const Padding(
                    padding: EdgeInsets.all(32),
                    child: Center(child: CircularProgressIndicator()),
                  )
                else if (_staffList.isEmpty)
                  Padding(
                    padding: const EdgeInsets.all(24),
                    child: Text(
                      _errorMessage ??
                          strings.tr(
                            'لا يوجد موظفون مسجلون في هذا الفرع. يرجى إضافة موظف من لوحة الإعدادات.',
                            'No staff members registered in this branch. Add a staff member from Settings.',
                          ),
                      textAlign: TextAlign.center,
                      style: TextStyle(color: semantic.textSecondary, fontSize: 13),
                    ),
                  )
                else ...[
                  // Staff selector chips
                  Align(
                    alignment: AlignmentDirectional.centerStart,
                    child: Text(
                      strings.tr('اختر الموظف:', 'Select staff member:'),
                      style: const TextStyle(
                        fontWeight: FontWeight.bold,
                        fontSize: 12,
                      ),
                    ),
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: _staffList.map((user) {
                      final isSelected = _selectedUser?.id == user.id;
                      return ChoiceChip(
                        label: Text(
                          '${user.name} (${user.role.localizedName(strings.isEnglish)})',
                        ),
                        selected: isSelected,
                        onSelected: _checking
                            ? null
                            : (selected) {
                                if (selected) {
                                  setState(() {
                                    _selectedUser = user;
                                    _enteredPin = '';
                                    _errorMessage = null;
                                  });
                                }
                              },
                      );
                    }).toList(),
                  ),
                  const SizedBox(height: 16),

                  // PIN dots indicator
                  if (_selectedUser != null) ...[
                    Text(
                      strings.tr(
                        'أدخل رمز PIN للموظف: ${_selectedUser!.name}',
                        'Enter PIN for: ${_selectedUser!.name}',
                      ),
                      style: const TextStyle(
                        fontWeight: FontWeight.bold,
                        fontSize: 13,
                      ),
                    ),
                    const SizedBox(height: 12),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: List.generate(4, (index) {
                        final isFilled = index < _enteredPin.length;
                        return Container(
                          margin: const EdgeInsets.symmetric(horizontal: 6),
                          width: 14,
                          height: 14,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: isFilled
                                ? semantic.textPrimary
                                : Colors.transparent,
                            border: Border.all(
                              color: isFilled
                                  ? semantic.textPrimary
                                  : semantic.textFaint,
                              width: 2,
                            ),
                          ),
                        );
                      }),
                    ),
                    if (_errorMessage != null) ...[
                      const SizedBox(height: 8),
                      Text(
                        _errorMessage!,
                        style: TextStyle(
                          color: semantic.danger,
                          fontSize: 12,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ],
                    const SizedBox(height: 16),

                    // Numeric Keypad
                    _buildNumericKeypad(semantic),
                  ],

                  if (activeUser != null && !isLocked) ...[
                    const Divider(height: 24),
                    OutlinedButton.icon(
                      onPressed: _checking
                          ? null
                          : () {
                              _getCubit().lockSession();
                              Navigator.pop(context);
                            },
                      icon: Icon(AppIcons.lock, size: 18, color: semantic.danger),
                      label: Text(
                        strings.tr('قفل الشاشة التشغيلية الآن', 'Lock Screen Now'),
                        style: TextStyle(color: semantic.danger),
                      ),
                      style: OutlinedButton.styleFrom(
                        side: BorderSide(color: semantic.danger),
                        minimumSize: const Size(double.infinity, 40),
                      ),
                    ),
                  ],
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildNumericKeypad(AppSemanticColors semantic) {
    return LayoutBuilder(
      builder: (context, constraints) {
        const horizontalMargin = 6.0;
        final rawWidth =
            (constraints.maxWidth - (horizontalMargin * 2 * 3)) / 3;
        final buttonWidth = rawWidth.clamp(36.0, 64.0).floorToDouble();
        return Column(
          children: [
            for (var row = 0; row < 3; row++)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    for (var col = 1; col <= 3; col++)
                      _buildKeyButton(
                        '${row * 3 + col}',
                        semantic,
                        width: buttonWidth,
                        horizontalMargin: horizontalMargin,
                      ),
                  ],
                ),
              ),
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Container(
                  width: buttonWidth,
                  height: 48,
                  margin: const EdgeInsets.symmetric(
                    horizontal: horizontalMargin,
                  ),
                ),
                _buildKeyButton(
                  '0',
                  semantic,
                  width: buttonWidth,
                  horizontalMargin: horizontalMargin,
                ),
                Container(
                  width: buttonWidth,
                  height: 48,
                  margin: const EdgeInsets.symmetric(
                    horizontal: horizontalMargin,
                  ),
                  child: IconButton(
                    tooltip: context.l10n.tr('مسح رقم', 'Backspace'),
                    icon: const Icon(AppIcons.backspace),
                    onPressed: _checking ? null : _onBackspace,
                  ),
                ),
              ],
            ),
          ],
        );
      },
    );
  }

  Widget _buildKeyButton(
    String label,
    AppSemanticColors semantic, {
    double width = 64,
    double horizontalMargin = 6,
  }) {
    return Container(
      width: width,
      height: 48,
      margin: EdgeInsets.symmetric(horizontal: horizontalMargin),
      child: OutlinedButton(
        style: OutlinedButton.styleFrom(padding: EdgeInsets.zero),
        onPressed: _checking ? null : () => _onKeyTap(label),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 20,
            fontWeight: FontWeight.bold,
            color: semantic.textPrimary,
          ),
        ),
      ),
    );
  }
}
