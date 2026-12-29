import 'package:material_ui/material_ui.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../../app/app_strings.dart';
import '../../../../core/design/app_colors.dart';
import '../../../../core/design/app_icons.dart';
import '../../../../core/design/design_tokens.dart';
import '../../../../core/di/injection.dart';
import '../cubit/staff_auth_cubit.dart';
import '../cubit/staff_auth_state.dart';
import '../dialogs/staff_switch_dialog.dart';

class ActiveStaffBadge extends StatelessWidget {
  final String merchantId;
  final String? branchId;

  const ActiveStaffBadge({super.key, required this.merchantId, this.branchId});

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
        final strings = context.l10n;
        final user = state.activeUser;
        final isLocked = state.isLocked;

        if (user == null) {
          return ActionChip(
            avatar: Icon(
              AppIcons.person,
              size: 16,
              color: semantic.textPrimary,
            ),
            label: Text(
              strings.signIn,
              style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
            ),
            backgroundColor: semantic.cardBackground,
            side: BorderSide(color: semantic.cardBorder),
            shape: const StadiumBorder(),
            onPressed: () => _openSwitchDialog(context, cubit),
          );
        }

        if (isLocked) {
          return ActionChip(
            avatar: Icon(AppIcons.lock, size: 16, color: semantic.danger),
            label: Text(
              strings.tr('${user.name} (مقفل)', '${user.name} (Locked)'),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 12,
                color: semantic.dangerOnContainer,
                fontWeight: FontWeight.w700,
              ),
            ),
            backgroundColor: semantic.dangerContainer,
            side: BorderSide(color: semantic.danger.withValues(alpha: 0.25)),
            shape: const StadiumBorder(),
            onPressed: () => _openSwitchDialog(context, cubit),
          );
        }

        final fullLabel =
            '${user.name} — ${user.role.localizedName(strings.isEnglish)}';

        return Tooltip(
          message: fullLabel,
          child: Material(
            color: Colors.transparent,
            child: InkWell(
              borderRadius: AppRadius.pill,
              onTap: () => _openSwitchDialog(context, cubit),
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 6),
                decoration: BoxDecoration(
                  color: semantic.cardBackground,
                  borderRadius: AppRadius.pill,
                  border: Border.all(color: semantic.cardBorder),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    CircleAvatar(
                      radius: 11,
                      backgroundColor: user.isOwner
                          ? semantic.textPrimary
                          : semantic.success,
                      child: Text(
                        user.name.isNotEmpty ? user.name[0] : 'U',
                        style: TextStyle(
                          color: semantic.cardBackground,
                          fontSize: 10.5,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    const SizedBox(width: 7),
                    Flexible(
                      child: Text(
                        user.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontWeight: FontWeight.w700,
                          fontSize: 12,
                          color: semantic.textPrimary,
                        ),
                      ),
                    ),
                    const SizedBox(width: 6),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 7,
                        vertical: 2,
                      ),
                      decoration: BoxDecoration(
                        color: user.isOwner
                            ? semantic.infoContainer
                            : semantic.successContainer,
                        borderRadius: AppRadius.pill,
                      ),
                      child: Text(
                        user.role.localizedName(strings.isEnglish),
                        maxLines: 1,
                        softWrap: false,
                        style: TextStyle(
                          fontSize: 10.5,
                          fontWeight: FontWeight.w700,
                          color: user.isOwner
                              ? semantic.infoOnContainer
                              : semantic.successOnContainer,
                        ),
                      ),
                    ),
                    const SizedBox(width: 5),
                    Icon(
                      AppIcons.exchange,
                      size: 15,
                      color: semantic.textSecondary,
                    ),
                  ],
                ),
              ),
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
        child: StaffSwitchDialog(merchantId: merchantId, branchId: branchId),
      ),
    );
  }
}
