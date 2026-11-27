import 'package:material_ui/material_ui.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import '../../../../app/app_theme.dart';
import '../../../../core/di/injection.dart';
import '../cubit/staff_auth_cubit.dart';
import '../cubit/staff_auth_state.dart';
import '../dialogs/staff_switch_dialog.dart';

class ActiveStaffBadge extends StatelessWidget {
  final String merchantId;
  final String? branchId;

  const ActiveStaffBadge({
    super.key,
    required this.merchantId,
    this.branchId,
  });

  @override
  Widget build(BuildContext context) {
    if (!getIt.isRegistered<StaffAuthCubit>()) {
      return const SizedBox.shrink();
    }

    StaffAuthCubit cubit;
    try {
      cubit = context.read<StaffAuthCubit>();
    } catch (_) {
      cubit = getIt<StaffAuthCubit>();
    }

    return BlocBuilder<StaffAuthCubit, StaffAuthState>(
      bloc: cubit,
      builder: (context, state) {
        final user = state.activeUser;
        final isLocked = state.isLocked;

        if (user == null) {
          return ActionChip(
            avatar: const Icon(Icons.person_outline, size: 18, color: AppTheme.slatePrimary),
            label: const Text('تسجيل الدخول', style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold)),
            backgroundColor: const Color(0xFFF1F5F9),
            onPressed: () => _openSwitchDialog(context, cubit),
          );
        }

        if (isLocked) {
          return ActionChip(
            avatar: const Icon(Icons.lock_rounded, size: 18, color: Colors.white),
            label: Text('${user.name} (مقفل)', style: const TextStyle(fontSize: 12, color: Colors.white, fontWeight: FontWeight.bold)),
            backgroundColor: AppTheme.roseDanger,
            onPressed: () => _openSwitchDialog(context, cubit),
          );
        }

        return InkWell(
          borderRadius: BorderRadius.circular(20),
          onTap: () => _openSwitchDialog(context, cubit),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
            decoration: BoxDecoration(
              color: const Color(0xFFF1F5F9),
              borderRadius: BorderRadius.circular(20),
              border: Border.all(color: const Color(0xFFCBD5E1)),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                CircleAvatar(
                  radius: 12,
                  backgroundColor: user.isOwner ? AppTheme.slatePrimary : AppTheme.emeraldAction,
                  child: Text(
                    user.name.isNotEmpty ? user.name[0] : 'U',
                    style: const TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.bold),
                  ),
                ),
                const SizedBox(width: 6),
                Flexible(child: Text(
                  user.name,
                  maxLines: 1, overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 12),
                )),
                const SizedBox(width: 4),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                  decoration: BoxDecoration(
                    color: user.isOwner ? const Color(0xFFEFF6FF) : const Color(0xFFECFDF5),
                    borderRadius: BorderRadius.circular(4),
                  ),
                  child: Text(
                    user.role.arabicName,
                    style: TextStyle(
                      fontSize: 10,
                      fontWeight: FontWeight.bold,
                      color: user.isOwner ? AppTheme.slatePrimary : AppTheme.emeraldAction,
                    ),
                  ),
                ),
                const SizedBox(width: 4),
                const Icon(Icons.swap_horiz_rounded, size: 16, color: AppTheme.slateSecondary),
              ],
            ),
          ),
        );
      },
    );
  }

  void _openSwitchDialog(BuildContext context, StaffAuthCubit cubit) {
    showDialog(
      context: context,
      builder: (_) => BlocProvider.value(
        value: cubit,
        child: StaffSwitchDialog(
          merchantId: merchantId,
          branchId: branchId,
        ),
      ),
    );
  }
}
