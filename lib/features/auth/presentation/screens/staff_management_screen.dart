import 'package:material_ui/material_ui.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import '../../../../core/design/app_colors.dart';
import '../../../../core/design/app_icons.dart';
import '../../../../core/design/app_tone.dart';
import '../../../../core/design/design_tokens.dart';
import '../../../../core/motion/motion.dart';
import '../../../../core/ui/app_card.dart';
import '../../../../core/ui/app_snack_bar.dart';
import '../../../../core/ui/loading_view.dart';
import '../../../../core/ui/state_views.dart';
import '../../../../core/ui/status_pill.dart';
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
    return Scaffold(
      appBar: AppBar(
        title: const Text('فريق العمل والصلاحيات'),
        centerTitle: false,
        actions: [
          IconButton(
            icon: const Icon(AppIcons.refresh),
            onPressed: () => context.read<StaffManagementCubit>().loadStaff(merchantId: merchantId, branchId: branchId),
          ),
        ],
      ),
      body: AppSwitcher(
        child: BlocBuilder<StaffManagementCubit, StaffManagementState>(
          builder: (context, state) {
            if (state.isLoading && state.staff.isEmpty) {
              return const LoadingView(key: ValueKey('staff-loading'), items: 6);
            }

            if (state.staff.isEmpty) {
              return EmptyStateView(
                key: const ValueKey('staff-empty'),
                icon: AppIcons.customers,
                title: 'لا يوجد موظفون مسجلون حالياً',
                hint: 'أضف الكاشير أو مديري الفروع لتخصيص الصلاحيات وأرقام PIN',
                action: FilledButton.icon(
                  onPressed: () => _openAddStaffDialog(context),
                  icon: const Icon(AppIcons.add, size: 18),
                  label: const Text('إضافة موظف جديد'),
                ),
              );
            }

            return ListView.separated(
              key: const ValueKey('staff-list'),
              padding: const EdgeInsets.all(AppSpacing.lg),
              itemCount: state.staff.length,
              separatorBuilder: (_, _) => const SizedBox(height: 10),
              itemBuilder: (context, index) {
                final user = state.staff[index];
                return _buildStaffCard(context, user, index);
              },
            );
          },
        ),
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => _openAddStaffDialog(context),
        icon: const Icon(AppIcons.person),
        label: const Text('إضافة موظف'),
      ),
    );
  }

  Widget _buildStaffCard(BuildContext context, UserProfile user, int index) {
    final semantic = AppSemanticColors.of(context);
    final ownerActive = !user.needsPinEnrollment && user.isOwner;

    return StaggeredEntrance(
      index: index,
      child: AppCard(
        padding: const EdgeInsets.all(AppSpacing.md),
        child: Row(
          children: [
            Container(
              width: 40,
              height: 40,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: ownerActive ? semantic.innerTile : semantic.successContainer,
                borderRadius: BorderRadius.circular(AppRadius.md),
              ),
              child: Text(
                user.name.isNotEmpty ? user.name[0] : 'U',
                style: TextStyle(
                  color: ownerActive ? semantic.textPrimary : semantic.success,
                  fontWeight: FontWeight.w800,
                  fontSize: 15,
                ),
              ),
            ),
            const SizedBox(width: AppSpacing.md),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Flexible(
                        child: Text(
                          user.name,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontWeight: FontWeight.w700,
                            fontSize: 15,
                            color: semantic.textPrimary,
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Flexible(
                        child: StatusPill(
                          label: user.needsPinEnrollment ? 'بانتظار إعادة التسجيل' : user.role.arabicName,
                          tone: ownerActive ? AppTone.info : AppTone.success,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 4),
                  Text(
                    user.needsPinEnrollment
                        ? 'اختر الدور وأعد تعيين رمز الدخول'
                        : user.isAllBranches ? 'صلاحية عامة (كل الفروع)' : 'فرع محدد',
                    style: TextStyle(fontSize: 11, color: semantic.textSecondary),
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
                      Icon(AppIcons.lock, size: 18),
                      SizedBox(width: 8),
                      Text('إعادة ضبط رمز PIN'),
                    ],
                  ),
                ),
                PopupMenuItem(
                  value: 'toggle_status',
                  child: Row(
                    children: [
                      Icon(user.isActive ? AppIcons.blocked : AppIcons.success, size: 18),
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
          return AlertDialog(
            title: const Text('إضافة موظف جديد'),
            content: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  TextField(
                    controller: nameCtrl,
                    decoration: const InputDecoration(labelText: 'اسم الموظف ثلاثي', border: OutlineInputBorder()),
                  ),
                  const SizedBox(height: AppSpacing.md),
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
                  const SizedBox(height: AppSpacing.md),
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
              FilledButton(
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
          );
        },
      ),
    );
  }

  void _openResetPinDialog(BuildContext context, UserProfile user) {
    final pinCtrl = TextEditingController();
    showDialog(
      context: context,
      builder: (dialogCtx) => AlertDialog(
        title: Text('إعادة ضبط PIN لـ ${user.name}'),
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
          FilledButton(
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
        showAppSnackBar(context, reloadError, type: AppSnackBarType.error);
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
    final semantic = AppSemanticColors.of(context);

    return PopScope(
      canPop: !_saving,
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
                const SizedBox(height: AppSpacing.md),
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
                  const SizedBox(height: AppSpacing.md),
                  Text(_error!, style: TextStyle(color: semantic.danger)),
                ],
              ],
            ),
          ),
        ),
        actions: [
          TextButton(onPressed: _saving ? null : () => Navigator.pop(context), child: const Text('إلغاء')),
          FilledButton(onPressed: _saving ? null : _save, child: const Text('إعادة تسجيل الموظف')),
        ],
      ),
    );
  }
}
