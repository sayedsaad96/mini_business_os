import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../../core/l10n/app_locale_state.dart';
import '../../domain/models/user_role.dart';
import '../../domain/repositories/staff_repository.dart';
import 'staff_management_state.dart';

class StaffManagementCubit extends Cubit<StaffManagementState> {
  final StaffRepository _staffRepository;

  StaffManagementCubit(this._staffRepository)
    : super(const StaffManagementState());

  Future<void> loadStaff({
    required String merchantId,
    String? branchId,
    bool includeInactive = true,
  }) async {
    emit(state.copyWith(isLoading: true, errorMessage: null));
    try {
      final list = await _staffRepository.getStaffMembers(
        merchantId: merchantId,
        branchId: branchId,
        includeInactive: includeInactive,
      );
      if (!isClosed) emit(state.copyWith(staff: list, isLoading: false));
    } catch (e) {
      if (!isClosed) {
        emit(
          state.copyWith(
            isLoading: false,
            errorMessage: l10n(
              'فشل تحميل فريق العمل: $e',
              'Failed to load staff: $e',
            ),
          ),
        );
      }
    }
  }

  Future<bool> addStaffMember({
    required String merchantId,
    String? branchId,
    required String name,
    required UserRole role,
    required String pin,
  }) async {
    emit(state.copyWith(isLoading: true, errorMessage: null));
    try {
      await _staffRepository.createStaffMember(
        merchantId: merchantId,
        branchId: branchId,
        name: name,
        role: role,
        pin: pin,
      );
      await loadStaff(merchantId: merchantId, branchId: branchId);
      emit(state.copyWith(isSuccess: true));
      return true;
    } catch (e) {
      emit(
        state.copyWith(
          isLoading: false,
          errorMessage: l10n(
            'فشل إضافة الموظف: $e',
            'Failed to add staff member: $e',
          ),
        ),
      );
      return false;
    }
  }

  Future<bool> updateStaffMember({
    required String merchantId,
    required String id,
    required String name,
    required UserRole role,
    String? branchId,
    bool? isActive,
  }) async {
    emit(state.copyWith(isLoading: true, errorMessage: null));
    try {
      await _staffRepository.updateStaffMember(
        id: id,
        name: name,
        role: role,
        branchId: branchId,
        isActive: isActive,
      );
      await loadStaff(merchantId: merchantId, branchId: branchId);
      emit(state.copyWith(isSuccess: true));
      return true;
    } catch (e) {
      emit(
        state.copyWith(
          isLoading: false,
          errorMessage: l10n(
            'فشل تعديل الموظف: $e',
            'Failed to update staff member: $e',
          ),
        ),
      );
      return false;
    }
  }

  Future<bool> resetStaffPin({
    required String id,
    required String newPin,
  }) async {
    try {
      await _staffRepository.setStaffPin(id: id, newPin: newPin);
      return true;
    } catch (e) {
      emit(
        state.copyWith(
          errorMessage: l10n(
            'فشل إعادة ضبط رمز PIN: $e',
            'Failed to reset PIN: $e',
          ),
        ),
      );
      return false;
    }
  }

  Future<bool> reenrollStaffMember({
    required String merchantId,
    String? branchId,
    required String id,
    required UserRole role,
    required String newPin,
  }) async {
    emit(state.copyWith(isLoading: true));
    try {
      await _staffRepository.reenrollStaffMember(
        id: id,
        role: role,
        newPin: newPin,
      );
      if (!isClosed) {
        await loadStaff(merchantId: merchantId, branchId: branchId);
      }
      return true;
    } catch (e) {
      if (!isClosed) {
        emit(
          state.copyWith(
            isLoading: false,
            errorMessage: l10n(
              'فشل إعادة تسجيل الموظف: $e',
              'Failed to re-enroll staff member: $e',
            ),
          ),
        );
      }
      return false;
    }
  }

  Future<void> toggleStaffStatus({
    required String merchantId,
    required String id,
    required bool isActive,
    String? branchId,
  }) async {
    final user = state.staff.where((u) => u.id == id).firstOrNull;
    if (user == null) return;
    await updateStaffMember(
      merchantId: merchantId,
      id: id,
      name: user.name,
      role: user.role,
      branchId: user.branchId,
      isActive: isActive,
    );
  }
}
