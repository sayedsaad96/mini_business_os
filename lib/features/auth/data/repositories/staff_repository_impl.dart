import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:drift/drift.dart';
import 'package:uuid/uuid.dart';

import '../../../../core/database/app_database.dart';
import '../../domain/models/pin_temporarily_blocked.dart';
import '../../domain/models/staff_session.dart';
import '../../domain/models/user_profile.dart';
import '../../domain/models/user_role.dart';
import '../../domain/repositories/staff_repository.dart';

class StaffRepositoryImpl implements StaffRepository {
  final AppDatabase _db;
  final Uuid _uuid;
  final StaffSession? Function()? _sessionForAdministration;
  final DateTime Function() _now;

  StaffRepositoryImpl(this._db, [Uuid? uuid])
    : _uuid = uuid ?? const Uuid(),
      _sessionForAdministration = null,
      _now = DateTime.now;

  StaffRepositoryImpl.withClock(this._db, this._now)
    : _uuid = const Uuid(),
      _sessionForAdministration = null;

  StaffRepositoryImpl.forActiveDevice(
    this._db,
    StaffSession? Function() session,
  ) : _uuid = const Uuid(),
      _sessionForAdministration = session,
      _now = DateTime.now;

  static const String _salt = 'mini_pos_salt_2026';
  static const _firstCooldownAt = 5;
  static const _baseCooldownSeconds = 30;
  static const _maxCooldownSeconds = 900;
  static const _maxCountedFailures = 10;

  String _hashPin(String pin) {
    final bytes = utf8.encode('$pin:$_salt');
    return sha256.convert(bytes).toString();
  }

  @override
  Future<List<UserProfile>> getStaffMembers({
    required String merchantId,
    String? branchId,
    bool includeInactive = false,
  }) async {
    final query = _db.select(_db.users)
      ..where((u) {
        var predicate = u.merchantId.equals(merchantId);
        if (!includeInactive) {
          predicate = predicate & u.isActive.equals(true);
        }
        if (branchId != null) {
          predicate = predicate & u.branchId.equals(branchId);
        }
        return predicate;
      })
      ..orderBy([
        (u) => OrderingTerm(expression: u.name, mode: OrderingMode.asc),
      ]);

    final rows = await query.get();
    return rows.map(_mapUserToProfile).toList();
  }

  @override
  Future<UserProfile?> getStaffById(String id) async {
    final row = await (_db.select(
      _db.users,
    )..where((u) => u.id.equals(id))).getSingleOrNull();
    return row != null ? _mapUserToProfile(row) : null;
  }

  @override
  Future<UserProfile> createStaffMember({
    required String merchantId,
    String? branchId,
    required String name,
    required UserRole role,
    required String pin,
  }) => _administer((session) async {
    await _requireOwner(session, merchantId, branchId);
    _requirePinFormat(pin);
    final id = _uuid.v4();
    final now = DateTime.now();
    final hashedPin = _hashPin(pin);

    await _db
        .into(_db.users)
        .insert(
          UsersCompanion.insert(
            id: id,
            merchantId: merchantId,
            branchId: Value(branchId),
            name: name,
            role: role.name,
            pinHash: hashedPin,
            isActive: const Value(true),
            createdAt: Value(now),
          ),
        );

    return UserProfile(
      id: id,
      merchantId: merchantId,
      branchId: branchId,
      name: name,
      role: role,
      isActive: true,
      createdAt: now,
    );
  });

  @override
  Future<UserProfile> updateStaffMember({
    required String id,
    required String name,
    required UserRole role,
    String? branchId,
    bool? isActive,
  }) => _administer((session) async {
    final current = await getStaffById(id);
    if (current == null) throw StateError('الموظف غير متاح');
    await _requireOwner(session, current.merchantId, current.branchId);
    if (session != null &&
        (branchId != null && branchId != session.branchId ||
            id == session.userId &&
                (role != UserRole.owner || isActive == false))) {
      throw StateError('هذا التغيير خارج صلاحية الإدارة في الفرع');
    }
    await (_db.update(_db.users)..where((u) => u.id.equals(id))).write(
      UsersCompanion(
        name: Value(name),
        role: Value(role.name),
        branchId: Value(branchId ?? current.branchId),
        isActive: isActive != null ? Value(isActive) : const Value.absent(),
      ),
    );

    final updated = await getStaffById(id);
    if (updated == null) {
      throw StateError('User with id $id not found after update');
    }
    return updated;
  });

  @override
  Future<void> setStaffPin({required String id, required String newPin}) =>
      _administer((session) async {
        final staff = await getStaffById(id);
        if (staff == null) throw StateError('الموظف غير متاح');
        await _requireOwner(session, staff.merchantId, staff.branchId);
        _requirePinFormat(newPin);
        final hashed = _hashPin(newPin);
        await (_db.update(_db.users)..where((u) => u.id.equals(id))).write(
          UsersCompanion(pinHash: Value(hashed)),
        );
      });

  void _requirePinFormat(String pin) {
    if (!RegExp(r'^\d{4}$').hasMatch(pin) || pin == '0000') {
      throw ArgumentError(
        'اختر رمزًا من أربعة أرقام مختلفًا عن الرمز الافتراضي',
      );
    }
  }

  Future<T> _administer<T>(Future<T> Function(StaffSession?) change) async {
    final readSession = _sessionForAdministration;
    final session = readSession?.call();
    if (readSession != null && session == null) {
      throw StateError('إدارة الموظفين تحتاج جلسة المالك في هذا الفرع');
    }
    return _db.transaction(() async {
      _verifyAdministrationSession(session);
      final updated = await change(session);
      _verifyAdministrationSession(session);
      return updated;
    });
  }

  Future<void> _requireOwner(
    StaffSession? session,
    String merchantId,
    String? branchId,
  ) async {
    if (session == null) return;
    if (session.merchantId != merchantId || session.branchId != branchId) {
      throw StateError('إدارة الموظفين تحتاج جلسة المالك في هذا الفرع');
    }
    final owner = await _db
        .customSelect(
          '''
      SELECT u.id FROM users u JOIN branches b ON b.id = u.branch_id AND b.merchant_id = u.merchant_id
      JOIN devices d ON d.branch_id = b.id AND d.merchant_id = b.merchant_id
      WHERE u.id = ? AND u.merchant_id = ? AND b.id = ? AND d.id = ? AND u.role = 'owner'
        AND u.is_active = 1 AND b.status = 'active' AND d.is_active = 1
        AND (SELECT COUNT(*) FROM devices WHERE is_active = 1) = 1
      ''',
          variables: [
            Variable(session.userId),
            Variable(merchantId),
            Variable(session.branchId),
            Variable(session.deviceId),
          ],
          readsFrom: {_db.users, _db.branches, _db.devices},
        )
        .getSingleOrNull();
    if (owner == null) {
      throw StateError('جلسة المالك غير متاحة لإدارة الموظفين');
    }
    _verifyAdministrationSession(session);
  }

  void _verifyAdministrationSession(StaffSession? session) {
    if (session != null &&
        _sessionForAdministration?.call()?.id != session.id) {
      throw StateError('تغيّرت جلسة المالك أثناء تعديل الموظف');
    }
  }

  @override
  Future<bool> verifyStaffPin({required String id, required String pin}) =>
      _db.transaction(() async {
        final row = await (_db.select(
          _db.users,
        )..where((u) => u.id.equals(id))).getSingleOrNull();
        if (row == null || !row.isActive) return false;
        final scope = jsonEncode(['staff', id]);
        final failures = await _checkAttemptLimit(scope);
        final matches = row.pinHash == _hashPin(pin);
        await _recordAttempt(scope, failures, success: matches);
        return matches;
      });

  @override
  Future<UserProfile?> verifyAnyManagerOrOwnerPin({
    required String merchantId,
    String? branchId,
    required String pin,
    UserRole minimumRole = UserRole.manager,
  }) => _db.transaction(() async {
    final scope = jsonEncode(['approval', merchantId, branchId]);
    final failures = await _checkAttemptLimit(scope);
    final hashed = _hashPin(pin);
    final users =
        await (_db.select(_db.users)..where(
              (u) =>
                  u.merchantId.equals(merchantId) &
                  u.isActive.equals(true) &
                  (branchId == null
                      ? const Constant(true)
                      : u.branchId.equals(branchId)),
            ))
            .get();
    final approver = users
        .where(
          (row) =>
              row.pinHash == hashed &&
              _safeRole(row.role).hierarchyLevel >= minimumRole.hierarchyLevel,
        )
        .singleOrNull;
    await _recordAttempt(scope, failures, success: approver != null);
    return approver == null ? null : _mapUserToProfile(approver);
  });

  Future<int> _checkAttemptLimit(String scope) async {
    final attempt = await (_db.select(
      _db.staffPinAttempts,
    )..where((a) => a.scope.equals(scope))).getSingleOrNull();
    final until = attempt?.blockedUntilMillis;
    if (until != null) {
      final remaining = until - _now().millisecondsSinceEpoch;
      if (remaining > 0) {
        throw PinTemporarilyBlocked(Duration(milliseconds: remaining));
      }
    }
    return attempt?.failures ?? 0;
  }

  Future<void> _recordAttempt(
    String scope,
    int previousFailures, {
    required bool success,
  }) async {
    if (success) {
      if (previousFailures > 0) {
        await (_db.delete(
          _db.staffPinAttempts,
        )..where((a) => a.scope.equals(scope))).go();
      }
      return;
    }
    final failures = (previousFailures + 1).clamp(1, _maxCountedFailures);
    int? deadline;
    if (failures >= _firstCooldownAt) {
      final exponent = failures - _firstCooldownAt;
      final seconds = (_baseCooldownSeconds * (1 << exponent)).clamp(
        0,
        _maxCooldownSeconds,
      );
      deadline = _now().millisecondsSinceEpoch + seconds * 1000;
    }
    await _db
        .into(_db.staffPinAttempts)
        .insertOnConflictUpdate(
          StaffPinAttemptsCompanion.insert(
            scope: scope,
            failures: failures,
            blockedUntilMillis: Value(deadline),
          ),
        );
  }

  UserRole _safeRole(String role) =>
      UserRole.values
          .where((value) => value.name == role.trim().toLowerCase())
          .firstOrNull ??
      UserRole.viewer;

  UserProfile _mapUserToProfile(User row) {
    return UserProfile(
      id: row.id,
      merchantId: row.merchantId,
      branchId: row.branchId,
      name: row.name,
      role: _safeRole(row.role),
      isActive: row.isActive,
      createdAt: row.createdAt,
    );
  }
}
