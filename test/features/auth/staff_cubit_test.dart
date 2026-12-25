import 'package:flutter_test/flutter_test.dart';
import 'package:mini_business_os/features/auth/domain/models/pin_temporarily_blocked.dart';
import 'package:mini_business_os/features/auth/domain/models/staff_session.dart';
import 'package:mini_business_os/features/auth/domain/models/user_profile.dart';
import 'package:mini_business_os/features/auth/domain/models/user_role.dart';
import 'package:mini_business_os/features/auth/domain/repositories/staff_repository.dart';
import 'package:mini_business_os/features/auth/domain/services/staff_auth_service.dart';
import 'package:mini_business_os/features/auth/presentation/cubit/staff_auth_cubit.dart';
import 'package:mini_business_os/features/auth/presentation/cubit/staff_management_cubit.dart';

class MockStaffRepository implements StaffRepository {
  final List<UserProfile> users = [];

  @override
  Future<List<UserProfile>> getStaffMembers({
    required String merchantId,
    String? branchId,
    bool includeInactive = false,
  }) async {
    return users.where((u) => u.merchantId == merchantId).toList();
  }

  @override
  Future<UserProfile?> getStaffById(String id) async {
    return users.where((u) => u.id == id).firstOrNull;
  }

  @override
  Future<UserProfile> createStaffMember({
    required String merchantId,
    String? branchId,
    List<String>? branchIds,
    required String name,
    required UserRole role,
    required String pin,
    bool isTemporaryPin = false,
  }) async {
    final user = UserProfile(
      id: 'u-${users.length + 1}',
      merchantId: merchantId,
      branchId: branchId,
      name: name,
      role: role,
      isActive: true,
      mustChangePin: isTemporaryPin,
      branchIds: branchIds ?? (branchId == null ? const [] : [branchId]),
      createdAt: DateTime.now(),
    );
    users.add(user);
    return user;
  }

  @override
  Future<UserProfile> updateStaffMember({
    required String id,
    required String name,
    required UserRole role,
    String? branchId,
    bool? isActive,
  }) async {
    final index = users.indexWhere((u) => u.id == id);
    final updated = users[index].copyWith(
      name: name,
      role: role,
      branchId: branchId,
      isActive: isActive,
    );
    users[index] = updated;
    return updated;
  }

  @override
  Future<void> setStaffPin({
    required String id,
    required String newPin,
    bool isTemporary = false,
  }) async {}

  @override
  Future<void> changeOwnPin({
    required String userId,
    required String currentPin,
    required String newPin,
  }) async {}

  @override
  Future<List<String>> getBranchMemberships(String userId) async => const [];

  @override
  Future<void> setBranchMemberships({
    required String userId,
    required List<String> branchIds,
  }) async {}

  @override
  Future<void> reenrollStaffMember({
    required String id,
    required UserRole role,
    required String newPin,
  }) async {
    final index = users.indexWhere((user) => user.id == id);
    users[index] = users[index].copyWith(role: role, isActive: true, needsPinEnrollment: false);
  }

  @override
  Future<bool> verifyStaffPin({required String id, required String pin, String? merchantId, String? branchId}) async {
    return pin == '1234';
  }

  @override
  Future<UserProfile?> verifyAnyManagerOrOwnerPin({
    required String merchantId,
    required String pin,
    String? branchId,
    UserRole minimumRole = UserRole.manager,
  }) async {
    if (pin == '5555') {
      return users.where((u) => u.role.hierarchyLevel >= minimumRole.hierarchyLevel).firstOrNull;
    }
    return null;
  }
}

class MockStaffAuthService implements StaffAuthService {
  UserProfile? _user;
  bool _locked = false;
  Duration? cooldown;

  @override
  UserProfile? get activeUser => _user;

  @override
  StaffSession? get activeSession => _locked || _user == null ? null : StaffSession(
    id: 'test-session', userId: _user!.id, merchantId: _user!.merchantId, branchId: 'b-1', deviceId: 'device',
  );

  @override
  bool get isLocked => _locked;

  @override
  Stream<UserProfile?> get activeUserStream => Stream.value(_user);

  @override
  Stream<bool> get lockStatusStream => Stream.value(_locked);

  @override
  void lockSession() {
    _locked = true;
  }

  @override
  Future<bool> switchActiveUser({required String userId, required String pin}) async {
    if (cooldown case final delay?) throw PinTemporarilyBlocked(delay);
    if (pin == '1234') {
      _user = UserProfile(
        id: userId,
        merchantId: 'm-1',
        name: 'كاشير متبدل',
        role: UserRole.cashier,
        isActive: true,
        createdAt: DateTime.now(),
      );
      _locked = false;
      return true;
    }
    return false;
  }

  @override
  Future<bool> unlockSession(String pin) async {
    if (cooldown case final delay?) throw PinTemporarilyBlocked(delay);
    if (pin == '1234') {
      _locked = false;
      return true;
    }
    return false;
  }

  @override
  Future<UserProfile?> verifyOverridePin({
    required String merchantId,
    required String pin,
    UserRole minimumRole = UserRole.manager,
  }) async {
    return null;
  }
}

void main() {
  late MockStaffRepository staffRepo;
  late MockStaffAuthService authService;

  setUp(() {
    staffRepo = MockStaffRepository();
    authService = MockStaffAuthService();
  });

  group('StaffAuthCubit & StaffManagementCubit Tests', () {
    test('StaffAuthCubit switches user successfully with valid PIN', () async {
      final cubit = StaffAuthCubit(authService);

      expect(cubit.state.activeUser, isNull);
      expect(cubit.state.isLocked, isFalse);

      final success = await cubit.switchUser('u-1', '1234');
      expect(success, isTrue);
      expect(cubit.state.activeUser?.name, 'كاشير متبدل');
      expect(cubit.state.isLocked, isFalse);

      // Lock session
      cubit.lockSession();
      expect(cubit.state.isLocked, isTrue);

      // Unlock with valid PIN
      final unlocked = await cubit.unlockSession('1234');
      expect(unlocked, isTrue);
      expect(cubit.state.isLocked, isFalse);
    });

    test('staff login and unlock show the remaining cooldown', () async {
      final cubit = StaffAuthCubit(authService);
      addTearDown(cubit.close);
      authService.cooldown = const Duration(milliseconds: 1201);

      expect(await cubit.switchUser('u-1', '1234'), isFalse);
      expect(cubit.state.errorMessage, 'محاولات كثيرة. أعد المحاولة بعد 2 ثانية.');
      expect(cubit.state.isLoading, isFalse);

      expect(await cubit.unlockSession('1234'), isFalse);
      expect(cubit.state.errorMessage, 'محاولات كثيرة. أعد المحاولة بعد 2 ثانية.');
    });

    test('StaffManagementCubit loads and creates team members', () async {
      final cubit = StaffManagementCubit(staffRepo);

      await cubit.loadStaff(merchantId: 'm-1');
      expect(cubit.state.staff, isEmpty);

      await cubit.addStaffMember(
        merchantId: 'm-1',
        branchId: 'b-1',
        name: 'محمد علي',
        role: UserRole.cashier,
        pin: '1234',
      );

      expect(cubit.state.staff.length, 1);
      expect(cubit.state.staff.first.name, 'محمد علي');
      expect(cubit.state.staff.first.role, UserRole.cashier);
    });
  });
}
