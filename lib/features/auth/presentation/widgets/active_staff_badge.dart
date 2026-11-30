import 'package:material_ui/material_ui.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../../core/design/app_colors.dart';
import '../../../../core/design/app_icons.dart';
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
        final semantic = AppSemanticColors.of(context);
        final user = state.activeUser;
        final isLocked = state.isLocked;

        if (user == null) {
          return ActionChip(
            avatar: Icon(AppIcons.person, size: 18, color: semantic.textPrimary),
            label: Text('تسجيل الدخول', style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold)),
            backgroundColor: semantic.innerTile,
            onPressed: () => _openSwitchDialog(context, cubit),
          );
        }

        if (isLocked) {
          return ActionChip(
            avatar: Icon(AppIcons.lock, size: 18, color: semantic.dangerContainer),
            label: Text('${user.name} (مقفل)', style: TextStyle(fontSize: 12, color: semantic.dangerContainer, fontWeight: FontWeight.bold)),
            backgroundColor: semantic.danger,
            onPressed: () => _openSwitchDialog(context, cubit),
          );
        }

        return InkWell(
          borderRadius: BorderRadius.circular(20),
          onTap: () => _openSwitchDialog(context, cubit),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
            decoration: BoxDecoration(
              color: semantic.innerTile,
              borderRadius: BorderRadius.circular(20),
              border: Border.all(color: semantic.cardBorder),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                CircleAvatar(
                  radius: 12,
                  backgroundColor: user.isOwner ? semantic.textPrimary : semantic.success,
                  child: Text(
                    user.name.isNotEmpty ? user.name[0] : 'U',
                    style: TextStyle(color: semantic.cardBackground, fontSize: 11, fontWeight: FontWeight.bold),
                  ),
                ),
                const SizedBox(width: 6),
                Flexible(child: Text(
                  user.name,
                  maxLines: 1, overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12, color: semantic.textPrimary),
                )),
                const SizedBox(width: 4),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                  decoration: BoxDecoration(
                    color: user.isOwner ? semantic.infoContainer : semantic.successContainer,
                    borderRadius: BorderRadius.circular(4),
                  ),
                  child: Text(
                    user.role.arabicName,
                    style: TextStyle(
                      fontSize: 10,
                      fontWeight: FontWeight.bold,
                      color: user.isOwner ? semantic.infoOnContainer : semantic.success,
                    ),
                  ),
                ),
                const SizedBox(width: 4),
                Icon(AppIcons.exchange, size: 16, color: semantic.textSecondary),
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
