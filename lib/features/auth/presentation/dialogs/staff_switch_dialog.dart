import 'package:material_ui/material_ui.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import '../../../../app/app_theme.dart';
import '../../../../core/di/injection.dart';
import '../../domain/models/user_profile.dart';
import '../../domain/repositories/staff_repository.dart';
import '../cubit/staff_auth_cubit.dart';

class StaffSwitchDialog extends StatefulWidget {
  final String merchantId;
  final String? branchId;

  const StaffSwitchDialog({
    super.key,
    required this.merchantId,
    this.branchId,
  });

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
        _staffList = list.where((user) => widget.branchId != null && user.branchId == widget.branchId).toList();
        _isLoading = false;
        final current = _getCubit().state.activeUser;
        _selectedUser = _staffList.where((u) => u.id == current?.id).firstOrNull;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _isLoading = false;
        _errorMessage = 'تعذر تحميل الموظفين';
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
    final success = await cubit.switchUser(_selectedUser!.id, _enteredPin);
    if (mounted) {
      setState(() => _checking = false);
      if (success) {
        Navigator.pop(context, true);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('مرحباً ${_selectedUser!.name} (${_selectedUser!.role.arabicName})'),
            backgroundColor: AppTheme.emeraldAction,
            duration: const Duration(seconds: 2),
          ),
        );
      } else {
        setState(() {
          _enteredPin = '';
          _errorMessage = cubit.state.errorMessage ?? 'تعذر تسجيل الدخول';
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final cubit = _getCubit();
    final activeUser = cubit.state.activeUser;
    final isLocked = cubit.state.isLocked;

    return Directionality(
      textDirection: TextDirection.rtl,
      child: Dialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        child: Container(
          width: 380,
          padding: const EdgeInsets.all(20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  const Expanded(child: Row(
                    children: [
                      Icon(Icons.badge_outlined, color: AppTheme.slatePrimary, size: 24),
                      SizedBox(width: 8),
                      Expanded(child: Text(
                        'تبديل الموظف النشط',
                        style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
                      )),
                    ],
                  )),
                  IconButton(
                    icon: const Icon(Icons.close, size: 20),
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
                  padding: EdgeInsets.all(24),
                  child: Text(
                    _errorMessage ?? 'لا يوجد موظفون مسجلون في هذا الفرع. يرجى إضافة موظف من لوحة الإعدادات.',
                    textAlign: TextAlign.center,
                    style: const TextStyle(color: AppTheme.slateSecondary, fontSize: 13),
                  ),
                )
              else ...[
                // Staff selector chips
                const Align(
                  alignment: Alignment.centerRight,
                  child: Text('اختر الموظف:', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12)),
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: _staffList.map((user) {
                    final isSelected = _selectedUser?.id == user.id;
                    return ChoiceChip(
                      label: Text('${user.name} (${user.role.arabicName})'),
                      selected: isSelected,
                      selectedColor: AppTheme.slatePrimary.withValues(alpha: 0.15),
                      onSelected: _checking ? null : (selected) {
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
                    'أدخل رمز PIN للموظف: ${_selectedUser!.name}',
                    style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13),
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
                          color: isFilled ? AppTheme.slatePrimary : Colors.transparent,
                          border: Border.all(
                            color: isFilled ? AppTheme.slatePrimary : const Color(0xFF94A3B8),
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
                      style: const TextStyle(color: AppTheme.roseDanger, fontSize: 12, fontWeight: FontWeight.bold),
                    ),
                  ],
                  const SizedBox(height: 16),

                  // Numeric Keypad
                  _buildNumericKeypad(),
                ],

                if (activeUser != null && !isLocked) ...[
                  const Divider(height: 24),
                  OutlinedButton.icon(
                    onPressed: _checking ? null : () {
                      _getCubit().lockSession();
                      Navigator.pop(context);
                    },
                    icon: const Icon(Icons.lock_outline, size: 18, color: AppTheme.roseDanger),
                    label: const Text('قفل الشاشة التشغيلية الآن', style: TextStyle(color: AppTheme.roseDanger)),
                    style: OutlinedButton.styleFrom(
                      side: const BorderSide(color: AppTheme.roseDanger),
                      minimumSize: const Size(double.infinity, 40),
                    ),
                  ),
                ],
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildNumericKeypad() {
    return Column(
      children: [
        for (var row = 0; row < 3; row++)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                for (var col = 1; col <= 3; col++)
                  _buildKeyButton('${row * 3 + col}'),
              ],
            ),
          ),
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            const SizedBox(width: 64, height: 48),
            _buildKeyButton('0'),
            Container(
              width: 64,
              height: 48,
              margin: const EdgeInsets.symmetric(horizontal: 6),
              child: IconButton(
                icon: const Icon(Icons.backspace_outlined),
                onPressed: _checking ? null : _onBackspace,
              ),
            ),
          ],
        ),
      ],
    );
  }

  Widget _buildKeyButton(String label) {
    return Container(
      width: 64,
      height: 48,
      margin: const EdgeInsets.symmetric(horizontal: 6),
      child: OutlinedButton(
        style: OutlinedButton.styleFrom(
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
          padding: EdgeInsets.zero,
        ),
        onPressed: _checking ? null : () => _onKeyTap(label),
        child: Text(
          label,
          style: const TextStyle(fontSize: 20, fontWeight: FontWeight.bold, color: AppTheme.slatePrimary),
        ),
      ),
    );
  }
}
