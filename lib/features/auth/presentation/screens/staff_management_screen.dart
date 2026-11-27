import 'package:material_ui/material_ui.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import '../../../../app/app_theme.dart';
import '../../domain/models/user_profile.dart';
import '../../domain/models/user_role.dart';
import '../cubit/staff_management_cubit.dart';
import '../cubit/staff_management_state.dart';

class StaffManagementScreen extends StatelessWidget {
  final String merchantId;
  final String? branchId;

  const StaffManagementScreen({
    super.key,
    required this.merchantId,
    this.branchId,
  });

  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('فريق العمل والصلاحيات', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 18)),
          centerTitle: false,
          actions: [
            IconButton(
              icon: const Icon(Icons.refresh_rounded),
              onPressed: () => context.read<StaffManagementCubit>().loadStaff(merchantId: merchantId, branchId: branchId),
            ),
          ],
        ),
        body: BlocBuilder<StaffManagementCubit, StaffManagementState>(
          builder: (context, state) {
            if (state.isLoading && state.staff.isEmpty) {
              return const Center(child: CircularProgressIndicator());
            }

            if (state.staff.isEmpty) {
              return Center(
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    const Icon(Icons.people_outline_rounded, size: 64, color: AppTheme.slateSecondary),
                    const SizedBox(height: 16),
                    const Text('لا يوجد موظفون مسجلون حالياً', style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
                    const SizedBox(height: 8),
                    const Text('أضف الكاشير أو مديري الفروع لتخصيص الصلاحيات وأرقام PIN', style: TextStyle(color: AppTheme.slateSecondary, fontSize: 13)),
                    const SizedBox(height: 16),
                    ElevatedButton.icon(
                      onPressed: () => _openAddStaffDialog(context),
                      icon: const Icon(Icons.add),
                      label: const Text('إضافة موظف جديد'),
                    ),
                  ],
                ),
              );
            }

            return ListView.separated(
              padding: const EdgeInsets.all(16),
              itemCount: state.staff.length,
              separatorBuilder: (_, _) => const SizedBox(height: 10),
              itemBuilder: (context, index) {
                final user = state.staff[index];
                return _buildStaffCard(context, user);
              },
            );
          },
        ),
        floatingActionButton: FloatingActionButton.extended(
          onPressed: () => _openAddStaffDialog(context),
          backgroundColor: AppTheme.slatePrimary,
          icon: const Icon(Icons.person_add_outlined, color: Colors.white),
          label: const Text('إضافة موظف', style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold)),
        ),
      ),
    );
  }

  Widget _buildStaffCard(BuildContext context, UserProfile user) {
    return Card(
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: const BorderSide(color: Color(0xFFE2E8F0)),
      ),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Row(
          children: [
            CircleAvatar(
              radius: 20,
              backgroundColor: !user.needsPinEnrollment && user.isOwner ? AppTheme.slatePrimary : AppTheme.emeraldAction,
              child: Text(
                user.name.isNotEmpty ? user.name[0] : 'U',
                style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Flexible(child: Text(user.name, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15))),
                      const SizedBox(width: 8),
                      Flexible(child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                        decoration: BoxDecoration(
                          color: !user.needsPinEnrollment && user.isOwner ? const Color(0xFFEFF6FF) : const Color(0xFFECFDF5),
                          borderRadius: BorderRadius.circular(4),
                        ),
                        child: Text(
                          user.needsPinEnrollment ? 'بانتظار إعادة التسجيل' : user.role.arabicName,
                          style: TextStyle(
                            fontSize: 10,
                            fontWeight: FontWeight.bold,
                            color: !user.needsPinEnrollment && user.isOwner ? AppTheme.slatePrimary : AppTheme.emeraldAction,
                          ),
                          overflow: TextOverflow.ellipsis,
                        ),
                      )),
                    ],
                  ),
                  const SizedBox(height: 4),
                  Text(
                    user.needsPinEnrollment
                        ? 'اختر الدور وأعد تعيين رمز الدخول'
                        : user.isAllBranches ? 'صلاحية عامة (كل الفروع)' : 'فرع محدد',
                    style: const TextStyle(fontSize: 11, color: AppTheme.slateSecondary),
                  ),
                ],
              ),
            ),
            PopupMenuButton<String>(
              onSelected: (val) {
                if (val == 'reenroll') {
                  _openReenrollDialog(context, user);
                } else if (val == 'reset_pin') {
                  _openResetPinDialog(context, user);
                } else if (val == 'toggle_status') {
                  context.read<StaffManagementCubit>().toggleStaffStatus(
                        merchantId: merchantId,
                        id: user.id,
                        isActive: !user.isActive,
                        branchId: branchId,
                      );
                }
              },
              itemBuilder: (context) => user.needsPinEnrollment ? [
                const PopupMenuItem(
                  value: 'reenroll',
                  child: Text('إعادة تسجيل الموظف'),
                ),
              ] : [
                const PopupMenuItem(
                  value: 'reset_pin',
                  child: Row(
                    children: [
                      Icon(Icons.lock_reset, size: 18),
                      SizedBox(width: 8),
                      Text('إعادة ضبط رمز PIN'),
                    ],
                  ),
                ),
                PopupMenuItem(
                  value: 'toggle_status',
                  child: Row(
                    children: [
                      Icon(user.isActive ? Icons.block : Icons.check_circle_outline, size: 18),
                      SizedBox(width: 8),
                      Text(user.isActive ? 'تعطيل الحساب' : 'تنشيط الحساب'),
                    ],
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  void _openReenrollDialog(BuildContext context, UserProfile user) {
    showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (_) => BlocProvider.value(
        value: context.read<StaffManagementCubit>(),
        child: _ReenrollStaffDialog(
          user: user,
          merchantId: merchantId,
          branchId: branchId,
        ),
      ),
    );
  }

  void _openAddStaffDialog(BuildContext context) {
    final nameCtrl = TextEditingController();
    final pinCtrl = TextEditingController();
    var selectedRole = UserRole.cashier;

    showDialog(
      context: context,
      builder: (dialogCtx) => StatefulBuilder(
        builder: (context, setDialogState) {
          return Directionality(
            textDirection: TextDirection.rtl,
            child: AlertDialog(
              title: const Text('إضافة موظف جديد', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
              content: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    TextField(
                      controller: nameCtrl,
                      decoration: const InputDecoration(labelText: 'اسم الموظف ثلاثي', border: OutlineInputBorder()),
                    ),
                    const SizedBox(height: 12),
                    DropdownButtonFormField<UserRole>(
                      initialValue: selectedRole,
                      decoration: const InputDecoration(labelText: 'الدور الوظيفي', border: OutlineInputBorder()),
                      items: UserRole.values.where((r) => r != UserRole.owner).map((r) {
                        return DropdownMenuItem(value: r, child: Text(r.arabicName));
                      }).toList(),
                      onChanged: (r) {
                        if (r != null) setDialogState(() => selectedRole = r);
                      },
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: pinCtrl,
                      keyboardType: TextInputType.number,
                      maxLength: 4,
                      obscureText: true,
                      decoration: const InputDecoration(
                        labelText: 'رمز PIN للدخول السريع (4 أرقام)',
                        border: OutlineInputBorder(),
                        counterText: '',
                      ),
                    ),
                  ],
                ),
              ),
              actions: [
                TextButton(onPressed: () => Navigator.pop(dialogCtx), child: const Text('إلغاء')),
                ElevatedButton(
                  onPressed: () {
                    final name = nameCtrl.text.trim();
                    final pin = pinCtrl.text.trim();
                    if (name.isNotEmpty && pin.length == 4) {
                      context.read<StaffManagementCubit>().addStaffMember(
                            merchantId: merchantId,
                            branchId: branchId,
                            name: name,
                            role: selectedRole,
                            pin: pin,
                          );
                      Navigator.pop(dialogCtx);
                    }
                  },
                  child: const Text('إضافة'),
                ),
              ],
            ),
          );
        },
      ),
    );
  }

  void _openResetPinDialog(BuildContext context, UserProfile user) {
    final pinCtrl = TextEditingController();
    showDialog(
      context: context,
      builder: (dialogCtx) => Directionality(
        textDirection: TextDirection.rtl,
        child: AlertDialog(
          title: Text('إعادة ضبط PIN لـ ${user.name}', style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
          content: TextField(
            controller: pinCtrl,
            keyboardType: TextInputType.number,
            maxLength: 4,
            obscureText: true,
            decoration: const InputDecoration(
              labelText: 'رمز PIN الجديد (4 أرقام)',
              border: OutlineInputBorder(),
              counterText: '',
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(dialogCtx), child: const Text('إلغاء')),
            ElevatedButton(
              onPressed: () {
                final pin = pinCtrl.text.trim();
                if (pin.length == 4) {
                  context.read<StaffManagementCubit>().resetStaffPin(id: user.id, newPin: pin);
                  Navigator.pop(dialogCtx);
                }
              },
              child: const Text('حفظ الرمز'),
            ),
          ],
        ),
      ),
    );
  }
}

class _ReenrollStaffDialog extends StatefulWidget {
  const _ReenrollStaffDialog({
    required this.user,
    required this.merchantId,
    required this.branchId,
  });

  final UserProfile user;
  final String merchantId;
  final String? branchId;

  @override
  State<_ReenrollStaffDialog> createState() => _ReenrollStaffDialogState();
}

class _ReenrollStaffDialogState extends State<_ReenrollStaffDialog> {
  final _formKey = GlobalKey<FormState>();
  final _pinController = TextEditingController();
  UserRole? _role;
  bool _saving = false;
  String? _error;

  @override
  void dispose() {
    _pinController.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_saving || !_formKey.currentState!.validate()) return;
    setState(() {
      _saving = true;
      _error = null;
    });
    final cubit = context.read<StaffManagementCubit>();
    final success = await cubit.reenrollStaffMember(
      merchantId: widget.merchantId,
      branchId: widget.branchId,
      id: widget.user.id,
      role: _role!,
      newPin: _pinController.text.trim(),
    );
    if (!mounted) return;
    if (success) {
      final reloadError = cubit.state.errorMessage;
      if (reloadError != null) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(reloadError)));
      }
      Navigator.of(context).pop();
    } else {
      setState(() {
        _saving = false;
        _error = cubit.state.errorMessage;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: !_saving,
      child: Directionality(
        textDirection: TextDirection.rtl,
        child: AlertDialog(
          title: Text('إعادة تسجيل ${widget.user.name}'),
          content: Form(
            key: _formKey,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  DropdownButtonFormField<UserRole>(
                    initialValue: _role,
                    decoration: const InputDecoration(labelText: 'الدور الوظيفي', border: OutlineInputBorder()),
                    items: UserRole.values.where((role) => role != UserRole.owner).map((role) {
                      return DropdownMenuItem(value: role, child: Text(role.arabicName));
                    }).toList(),
                    onChanged: _saving ? null : (role) => setState(() => _role = role),
                    validator: (role) => role == null ? 'اختر الدور الوظيفي' : null,
                  ),
                  const SizedBox(height: 12),
                  TextFormField(
                    controller: _pinController,
                    enabled: !_saving,
                    keyboardType: TextInputType.number,
                    maxLength: 4,
                    obscureText: true,
                    decoration: const InputDecoration(
                      labelText: 'رمز PIN الجديد (4 أرقام)',
                      border: OutlineInputBorder(),
                      counterText: '',
                    ),
                    validator: (pin) => pin != '0000' && RegExp(r'^\d{4}$').hasMatch(pin ?? '')
                        ? null
                        : 'اختر رمز PIN من أربعة أرقام غير 0000',
                  ),
                  if (_error != null) ...[
                    const SizedBox(height: 12),
                    Text(_error!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
                  ],
                ],
              ),
            ),
          ),
          actions: [
            TextButton(onPressed: _saving ? null : () => Navigator.pop(context), child: const Text('إلغاء')),
            ElevatedButton(onPressed: _saving ? null : _save, child: const Text('إعادة تسجيل الموظف')),
          ],
        ),
      ),
    );
  }
}
