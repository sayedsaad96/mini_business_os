import '../models/user_profile.dart';
import '../models/user_role.dart';

abstract class StaffRepository {
  Future<List<UserProfile>> getStaffMembers({
    required String merchantId,
    String? branchId,
    bool includeInactive = false,
  });

  Future<UserProfile?> getStaffById(String id);

  Future<UserProfile> createStaffMember({
    required String merchantId,
    String? branchId,
    List<String>? branchIds,
    required String name,
    required UserRole role,
    required String pin,
    bool isTemporaryPin = false,
  });

  Future<UserProfile> updateStaffMember({
    required String id,
    required String name,
    required UserRole role,
    String? branchId,
    bool? isActive,
  });

  Future<void> setStaffPin({
    required String id,
    required String newPin,
    bool isTemporary = false,
  });

  Future<void> changeOwnPin({
    required String userId,
    required String currentPin,
    required String newPin,
  });

  Future<List<String>> getBranchMemberships(String userId);

  Future<void> setBranchMemberships({
    required String userId,
    required List<String> branchIds,
  });

  Future<void> reenrollStaffMember({
    required String id,
    required UserRole role,
    required String newPin,
  });

  Future<bool> verifyStaffPin({
    required String id,
    required String pin,
    String? merchantId,
    String? branchId,
  });

  Future<UserProfile?> verifyAnyManagerOrOwnerPin({
    required String merchantId,
    String? branchId,
    required String pin,
    UserRole minimumRole = UserRole.manager,
  });
}
