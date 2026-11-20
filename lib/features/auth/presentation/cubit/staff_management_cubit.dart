import 'package:flutter_bloc/flutter_bloc.dart';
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
        emit(state.copyWith(isLoading: false, errorMessage: 'فشل تحميل فريق العمل: $e'));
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
      emit(state.copyWith(isLoading: false, errorMessage: 'فشل إضافة الموظف: $e'));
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
      emit(state.copyWith(isLoading: false, errorMessage: 'فشل تعديل الموظف: $e'));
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
      emit(state.copyWith(errorMessage: 'فشل إعادة ضبط رمز PIN: $e'));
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
      if (!isClosed) await loadStaff(merchantId: merchantId, branchId: branchId);
      return true;
    } catch (e) {
      if (!isClosed) {
        emit(state.copyWith(isLoading: false, errorMessage: 'فشل إعادة تسجيل الموظف: $e'));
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
