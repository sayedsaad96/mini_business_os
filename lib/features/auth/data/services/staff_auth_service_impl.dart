import 'dart:async';

import 'package:drift/drift.dart';

import 'package:uuid/uuid.dart';

import '../../../../core/database/app_database.dart';
import '../../../activation/domain/repositories/activation_repository.dart';
import '../../domain/models/staff_session.dart';
import '../../domain/models/user_profile.dart';
import '../../domain/models/user_role.dart';
import '../../domain/repositories/staff_repository.dart';
import '../../domain/services/staff_auth_service.dart';

class StaffAuthServiceImpl implements StaffAuthService {
  StaffAuthServiceImpl(
    this._staffRepository,
    this._activationRepository, {
    this.db,
  });

  final AppDatabase? db;
  final StaffRepository _staffRepository;
  final ActivationRepository _activationRepository;
  UserProfile? _activeUser;
  StaffSession? _session;
  bool _isLocked = true;
  int _attempt = 0;
  final _userController = StreamController<UserProfile?>.broadcast();
  final _lockController = StreamController<bool>.broadcast();

  @override
  UserProfile? get activeUser => _activeUser;
  @override
  StaffSession? get activeSession => _isLocked ? null : _session;
  @override
  bool get isLocked => _isLocked;
  @override
  Stream<UserProfile?> get activeUserStream => _userController.stream;
  @override
  Stream<bool> get lockStatusStream => _lockController.stream;

  Future<({String merchantId, String branchId, String deviceId})?>
  _scope() async {
    final device = await _activationRepository.getActiveDevice();
    final branch = await _activationRepository.getActiveBranch();
    if (device == null ||
        !device.isActive ||
        device.branchId == null ||
        branch == null ||
        branch.id != device.branchId ||
        branch.merchantId != device.merchantId ||
        branch.status != 'active') {
      return null;
    }
    return (
      merchantId: device.merchantId,
      branchId: branch.id,
      deviceId: device.id,
    );
  }

  bool _matches(
    UserProfile? user,
    ({String merchantId, String branchId, String deviceId})? scope,
  ) {
    if (user == null ||
        scope == null ||
        !user.isActive ||
        user.merchantId != scope.merchantId) {
      return false;
    }
    if (user.branchIds.isNotEmpty) {
      return user.branchIds.contains(scope.branchId);
    }
    return user.branchId != null &&
        user.branchId!.isNotEmpty &&
        user.branchId == scope.branchId;
  }

  @override
  Future<bool> switchActiveUser({
    required String userId,
    required String pin,
  }) async {
    final attempt = ++_attempt;
    final scope = await _scope();
    final before = await _staffRepository.getStaffById(userId);
    if (attempt != _attempt || scope == null || !_matches(before, scope)) {
      return false;
    }
    if (!await _staffRepository.verifyStaffPin(
      id: userId,
      pin: pin,
      merchantId: scope.merchantId,
      branchId: scope.branchId,
    )) {
      return false;
    }
    final after = await _staffRepository.getStaffById(userId);
    final currentScope = await _scope();
    if (attempt != _attempt ||
        scope != currentScope ||
        !_matches(after, currentScope) ||
        before!.role != after!.role ||
        before.name != after.name) {
      return false;
    }
    final db = this.db;
    if (db != null) {
      final shifts =
          await (db.select(db.cashShifts)..where(
                (row) =>
                    row.merchantId.equals(scope.merchantId) &
                    row.branchId.equals(scope.branchId) &
                    row.status.isIn(['open', 'close_pending_approval']),
              ))
              .get();
      if (shifts.any((shift) {
        final ownerCanRecover =
            shift.status == 'open' && after.role == UserRole.owner;
        final matchesStaff =
            shift.userId == userId || (shift.userId == null && ownerCanRecover);
        final matchesDevice =
            shift.deviceId == scope.deviceId ||
            (shift.deviceId == null && shift.status == 'open');
        return !matchesStaff || !matchesDevice;
      })) {
        throw const StaffHandoffBlocked();
      }
      if (attempt != _attempt || scope != await _scope()) return false;
    }
    _activeUser = after;
    _session = StaffSession(
      id: const Uuid().v4(),
      userId: after.id,
      merchantId: currentScope!.merchantId,
      branchId: currentScope.branchId,
      deviceId: currentScope.deviceId,
    );
    _isLocked = false;
    _userController.add(after);
    _lockController.add(false);
    return true;
  }

  @override
  void lockSession() {
    _attempt++;
    _session = null;
    _isLocked = true;
    _lockController.add(true);
  }

  @override
  Future<bool> unlockSession(String pin) async {
    final user = _activeUser;
    if (user == null) {
      _attempt++;
      return false;
    }
    return switchActiveUser(userId: user.id, pin: pin);
  }

  @override
  Future<UserProfile?> verifyOverridePin({
    required String merchantId,
    required String pin,
    UserRole minimumRole = UserRole.manager,
  }) async {
    final session = activeSession;
    final scope = await _scope();
    if (session == null ||
        scope == null ||
        merchantId != scope.merchantId ||
        session.merchantId != scope.merchantId ||
        session.branchId != scope.branchId ||
        session.deviceId != scope.deviceId) {
      return null;
    }
    final actor = await _staffRepository.getStaffById(session.userId);
    if (!_matches(actor, scope) || activeSession != session) return null;
    final role = minimumRole.hierarchyLevel < UserRole.manager.hierarchyLevel
        ? UserRole.manager
        : minimumRole;
    final manager = await _staffRepository.verifyAnyManagerOrOwnerPin(
      merchantId: merchantId,
      branchId: scope.branchId,
      pin: pin,
      minimumRole: role,
    );
    final currentScope = await _scope();
    final currentManager = manager == null
        ? null
        : await _staffRepository.getStaffById(manager.id);
    final currentActor = await _staffRepository.getStaffById(session.userId);
    if (activeSession != session ||
        currentScope != scope ||
        !_matches(currentActor, scope) ||
        !_matches(currentManager, scope) ||
        currentManager!.role.hierarchyLevel < role.hierarchyLevel ||
        currentManager.role != manager!.role) {
      return null;
    }
    return currentManager;
  }

  void dispose() {
    _attempt++;
    _session = null;
    _isLocked = true;
    _userController.close();
    _lockController.close();
  }
}
