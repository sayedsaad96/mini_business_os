import 'package:drift/drift.dart';

import '../../../../core/database/app_database.dart';
import '../models/app_capability.dart';
import '../models/staff_session.dart';
import '../models/user_role.dart';
import 'staff_auth_service.dart';

/// Enforces explicit role capabilities, branch memberships, active staff state,
/// and forced temporary-PIN rotation across routes, repositories, and exports.
class StaffAccessAuthorizer {
  const StaffAccessAuthorizer(this._db, this._auth);

  final AppDatabase _db;
  final StaffAuthService _auth;

  static const revokedStaffMessage =
      'تم إيقاف صلاحية هذا المستخدم. تم حفظ العمليات السابقة، ولا يمكن تنفيذ عمليات جديدة.';
  static const mustChangePinMessage =
      'يلزم تغيير رمز PIN المؤقت قبل متابعة العمل';
  static const accessDeniedMessage = 'ليس لديك صلاحية تنفيذ هذا الإجراء';
  static const signInRequiredMessage = 'سجّل الدخول بحساب موظف مخوّل أولًا';

  /// Synchronous check for UI routing and navigation filtering.
  bool canAccess(AppCapability capability, {String? branchId}) {
    final session = _auth.activeSession;
    final user = _auth.activeUser;
    if (_auth.isLocked || session == null || user == null || !user.isActive) {
      return false;
    }
    if (user.mustChangePin) return false;
    if (branchId != null && session.branchId != branchId) return false;
    if (user.branchIds.isNotEmpty) {
      final target = branchId ?? session.branchId;
      if (!user.branchIds.contains(target)) return false;
    } else if (user.branchId == null || user.branchId!.isEmpty) {
      return false;
    } else if (branchId != null && user.branchId != branchId) {
      return false;
    }
    return capabilitiesForRole(user.role).contains(capability);
  }

  /// Authoritative database-backed check for repository calls and exports.
  Future<StaffSession> requireCapability(
    AppCapability capability, {
    String? merchantId,
    String? branchId,
  }) async {
    final session = _auth.activeSession;
    final activeUser = _auth.activeUser;
    if (_auth.isLocked || session == null || activeUser == null) {
      throw StateError(signInRequiredMessage);
    }
    if (merchantId != null && session.merchantId != merchantId) {
      throw StateError(accessDeniedMessage);
    }
    final targetBranchId = branchId ?? session.branchId;
    if (branchId != null && session.branchId != branchId) {
      throw StateError(accessDeniedMessage);
    }

    final devices = await (_db.select(_db.devices)
          ..where((row) => row.isActive.equals(true))
          ..limit(2))
        .get();
    if (devices.length != 1) {
      throw StateError(accessDeniedMessage);
    }
    final device = devices.single;
    if (device.id != session.deviceId ||
        device.merchantId != session.merchantId ||
        device.branchId == null ||
        device.branchId != session.branchId) {
      throw StateError(accessDeniedMessage);
    }

    final userRow = await (_db.select(_db.users)
          ..where(
            (row) =>
                row.id.equals(session.userId) &
                row.merchantId.equals(session.merchantId),
          ))
        .getSingleOrNull();
    if (userRow == null) {
      throw StateError(accessDeniedMessage);
    }
    if (!userRow.isActive || userRow.disabledAt != null) {
      throw StateError(revokedStaffMessage);
    }
    if (userRow.mustChangePin) {
      throw StateError(mustChangePinMessage);
    }

    final memberships = await (_db.select(_db.userBranchMemberships)
          ..where(
            (row) =>
                row.userId.equals(userRow.id) &
                row.merchantId.equals(session.merchantId),
          ))
        .get();
    final hasBranchAccess = memberships.isNotEmpty
        ? memberships.any((row) => row.branchId == targetBranchId)
        : (userRow.branchId != null &&
            userRow.branchId!.isNotEmpty &&
            userRow.branchId == targetBranchId);
    if (!hasBranchAccess) {
      throw StateError(accessDeniedMessage);
    }

    final branch = await (_db.select(_db.branches)
          ..where(
            (row) =>
                row.id.equals(targetBranchId) &
                row.merchantId.equals(session.merchantId) &
                row.status.equals('active'),
          ))
        .getSingleOrNull();
    if (branch == null) {
      throw StateError(accessDeniedMessage);
    }

    final role = UserRole.fromString(userRow.role);
    if (!capabilitiesForRole(role).contains(capability)) {
      throw StateError(accessDeniedMessage);
    }
    return session;
  }
}
