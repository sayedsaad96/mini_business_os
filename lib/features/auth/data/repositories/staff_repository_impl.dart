import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:drift/drift.dart';
import 'package:uuid/uuid.dart';

import '../../../../core/database/app_database.dart';
import '../../../../core/l10n/app_locale_state.dart';
import '../../domain/models/pin_temporarily_blocked.dart';
import '../../domain/models/staff_session.dart';
import '../../domain/models/user_profile.dart';
import '../../domain/models/user_role.dart';
import '../../domain/repositories/staff_repository.dart';
import '../services/staff_pin_credentials.dart';

class StaffRepositoryImpl implements StaffRepository {
  final AppDatabase _db;
  final Uuid _uuid;
  final StaffSession? Function()? _sessionForAdministration;
  final DateTime Function() _now;
  final StaffPinCredentials _credentials;

  StaffRepositoryImpl(this._db, {Uuid? uuid, StaffPinCredentials? credentials})
    : _uuid = uuid ?? const Uuid(),
      _sessionForAdministration = null,
      _now = DateTime.now,
      _credentials = credentials ?? StaffPinCredentials();

  StaffRepositoryImpl.withClock(
    this._db,
    this._now, {
    StaffPinCredentials? credentials,
  }) : _uuid = const Uuid(),
       _sessionForAdministration = null,
       _credentials = credentials ?? StaffPinCredentials();

  StaffRepositoryImpl.forActiveDevice(
    this._db,
    StaffSession? Function() session, {
    StaffPinCredentials? credentials,
  }) : _uuid = const Uuid(),
       _sessionForAdministration = session,
       _now = DateTime.now,
       _credentials = credentials ?? StaffPinCredentials();

  static const String _salt = 'mini_pos_salt_2026';
  static const _firstCooldownAt = 5;
  static const _baseCooldownSeconds = 30;
  static const _maxCooldownSeconds = 900;
  static const _maxCountedFailures = 10;

  bool _isAllowedPin(String pin) =>
      RegExp(r'^\d{4}$').hasMatch(pin) && pin != '0000';

  String _pinIdentity(String merchantId, String userId) =>
      jsonEncode([merchantId, userId]);

  Future<String> _sealPin(String merchantId, String userId, String pin) async {
    // Acquire the SQLite write lock before a first use of the installation key.
    // A second process cannot provision a different key for the same database.
    await _db.customStatement('UPDATE users SET pin_hash = pin_hash WHERE 0');
    final modernUser =
        await (_db.select(_db.users)
              ..where(
                (user) =>
                    user.pinHash.like('${StaffPinCredentials.modernPrefix}%'),
              )
              ..limit(1))
            .getSingleOrNull();
    return _credentials.encode(
      pin: pin,
      identity: _pinIdentity(merchantId, userId),
      allowSecretCreation: modernUser == null,
    );
  }

  Future<bool> _matchesPin(User user, String pin) async {
    if (!_isAllowedPin(pin)) return false;
    if (StaffPinCredentials.isLegacy(user.pinHash)) {
      final computed = sha256.convert(utf8.encode('$pin:$_salt')).toString();
      var diff = 0;
      for (var i = 0; i < computed.length; i++) {
        diff |= computed.codeUnitAt(i) ^ user.pinHash.codeUnitAt(i);
      }
      return diff == 0;
    }
    return _credentials.verify(
      pin: pin,
      identity: _pinIdentity(user.merchantId, user.id),
      verifier: user.pinHash,
    );
  }

  Future<void> _upgradeLegacyPin(User user, String pin) async {
    if (!StaffPinCredentials.isLegacy(user.pinHash)) return;
    final sealed = await _sealPin(user.merchantId, user.id, pin);
    final changed =
        await (_db.update(_db.users)..where(
              (row) =>
                  row.id.equals(user.id) & row.pinHash.equals(user.pinHash),
            ))
            .write(UsersCompanion(pinHash: Value(sealed)));
    if (changed != 1) {
      throw StateError(
        l10n(
          'تغيّر رمز الموظف أثناء التحقق',
          'Staff PIN changed during verification',
        ),
      );
    }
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
          predicate =
              predicate & u.isActive.equals(true) & u.pinHash.equals('').not();
        }
        return predicate;
      })
      ..orderBy([
        (u) => OrderingTerm(expression: u.name, mode: OrderingMode.asc),
      ]);

    final rows = await query.get();
    final memberships = await (_db.select(
      _db.userBranchMemberships,
    )..where((m) => m.merchantId.equals(merchantId))).get();
    final memberBranches = <String, List<String>>{};
    for (final membership in memberships) {
      memberBranches
          .putIfAbsent(membership.userId, () => <String>[])
          .add(membership.branchId);
    }

    final profiles = <UserProfile>[];
    for (final row in rows) {
      final explicit = memberBranches[row.id] ?? const <String>[];
      if (branchId != null) {
        final allowed = explicit.isNotEmpty
            ? explicit.contains(branchId)
            : (row.branchId != null &&
                  row.branchId!.isNotEmpty &&
                  row.branchId == branchId);
        if (!allowed) continue;
      }
      profiles.add(_mapUserToProfile(row, branchIds: explicit));
    }
    return profiles;
  }

  @override
  Future<UserProfile?> getStaffById(String id) async {
    final row = await (_db.select(
      _db.users,
    )..where((u) => u.id.equals(id))).getSingleOrNull();
    if (row == null) return null;
    final branchIds = await getBranchMemberships(id);
    return _mapUserToProfile(row, branchIds: branchIds);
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
  }) => _administer((session) async {
    final resolvedBranches = {
      if (branchId != null && branchId.isNotEmpty) branchId,
      ...?branchIds?.where((b) => b.isNotEmpty),
    }.toList(growable: false);
    final primaryBranch =
        branchId ??
        (resolvedBranches.isNotEmpty ? resolvedBranches.first : null);
    await _requireOwner(session, merchantId, primaryBranch);
    _requirePinFormat(pin);
    final id = _uuid.v4();
    final now = DateTime.now();
    final hashedPin = await _sealPin(merchantId, id, pin);

    await _db
        .into(_db.users)
        .insert(
          UsersCompanion.insert(
            id: id,
            merchantId: merchantId,
            branchId: Value(primaryBranch),
            name: name,
            role: role.name,
            pinHash: hashedPin,
            isActive: const Value(true),
            mustChangePin: Value(isTemporaryPin),
            pinUpdatedAt: Value(now),
            createdAt: Value(now),
          ),
        );
    for (final targetBranchId in resolvedBranches) {
      await _db
          .into(_db.userBranchMemberships)
          .insertOnConflictUpdate(
            UserBranchMembershipsCompanion.insert(
              userId: id,
              merchantId: merchantId,
              branchId: targetBranchId,
              createdAt: Value(now),
            ),
          );
    }
    await _db
        .into(_db.auditLogs)
        .insert(
          AuditLogsCompanion.insert(
            id: _uuid.v4(),
            merchantId: merchantId,
            branchId: Value(primaryBranch),
            userId: Value(session?.userId),
            action: isTemporaryPin
                ? 'staff.temporary_pin_issued'
                : 'staff.created',
            entityType: 'staff',
            entityId: id,
            detailsJson: Value(
              jsonEncode({
                'role': role.name,
                'branchIds': resolvedBranches,
                'isTemporaryPin': isTemporaryPin,
              }),
            ),
            createdAt: Value(now),
          ),
        );

    return UserProfile(
      id: id,
      merchantId: merchantId,
      branchId: primaryBranch,
      name: name,
      role: role,
      isActive: true,
      mustChangePin: isTemporaryPin,
      branchIds: resolvedBranches,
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
    if (current == null) {
      throw StateError(l10n('الموظف غير متاح', 'Staff member is unavailable'));
    }
    await _requireOwner(session, current.merchantId, current.branchId);
    if (current.needsPinEnrollment && isActive == true) {
      throw StateError(
        l10n(
          'أعد تسجيل الموظف لتعيين دوره ورمز دخوله',
          'Re-enroll the staff member to assign a role and PIN',
        ),
      );
    }
    if (session != null &&
        (branchId != null && branchId != session.branchId ||
            id == session.userId &&
                (role != UserRole.owner || isActive == false))) {
      throw StateError(
        l10n(
          'هذا التغيير خارج صلاحية الإدارة في الفرع',
          'This change is outside branch management permissions',
        ),
      );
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
  Future<void> setStaffPin({
    required String id,
    required String newPin,
    bool isTemporary = false,
  }) => _administer((session) async {
    final staff = await getStaffById(id);
    if (staff == null) {
      throw StateError(l10n('الموظف غير متاح', 'Staff member is unavailable'));
    }
    await _requireOwner(session, staff.merchantId, staff.branchId);
    if (staff.needsPinEnrollment) {
      throw StateError(
        l10n(
          'أعد تسجيل الموظف لتعيين دوره ورمز دخوله',
          'Re-enroll the staff member to assign a role and PIN',
        ),
      );
    }
    _requirePinFormat(newPin);
    final now = _now();
    final hashed = await _sealPin(staff.merchantId, id, newPin);
    await (_db.update(_db.users)..where((u) => u.id.equals(id))).write(
      UsersCompanion(
        pinHash: Value(hashed),
        mustChangePin: Value(isTemporary),
        pinUpdatedAt: Value(now),
      ),
    );
    await _db
        .into(_db.auditLogs)
        .insert(
          AuditLogsCompanion.insert(
            id: _uuid.v4(),
            merchantId: staff.merchantId,
            branchId: Value(staff.branchId),
            userId: Value(session?.userId),
            action: isTemporary
                ? 'staff.temporary_pin_issued'
                : 'staff.pin_reset',
            entityType: 'staff',
            entityId: id,
            detailsJson: Value(jsonEncode({'isTemporary': isTemporary})),
            createdAt: Value(now),
          ),
        );
  });

  @override
  Future<void> changeOwnPin({
    required String userId,
    required String currentPin,
    required String newPin,
  }) => _db.transaction(() async {
    if (currentPin == newPin) {
      throw ArgumentError(
        l10n(
          'يجب اختيار رمز PIN جديد مختلف عن الرمز الحالي',
          'New PIN must be different from the current PIN',
        ),
      );
    }
    _requirePinFormat(newPin);
    final row = await (_db.select(
      _db.users,
    )..where((u) => u.id.equals(userId))).getSingleOrNull();
    if (row == null || !row.isActive || row.disabledAt != null) {
      throw StateError(
        l10n('حساب الموظف غير متاح', 'Staff account is unavailable'),
      );
    }
    final scope = jsonEncode(['staff', userId]);
    final failures = await _checkAttemptLimit(scope);
    final matches = await _matchesPin(row, currentPin);
    await _recordAttempt(scope, failures, success: matches);
    if (!matches) {
      throw StateError(
        l10n('رمز PIN الحالي غير صحيح', 'Current PIN is incorrect'),
      );
    }
    final now = _now();
    final sealed = await _sealPin(row.merchantId, userId, newPin);
    await (_db.update(_db.users)..where((u) => u.id.equals(userId))).write(
      UsersCompanion(
        pinHash: Value(sealed),
        mustChangePin: const Value(false),
        pinUpdatedAt: Value(now),
      ),
    );
    await _db
        .into(_db.auditLogs)
        .insert(
          AuditLogsCompanion.insert(
            id: _uuid.v4(),
            merchantId: row.merchantId,
            branchId: Value(row.branchId),
            userId: Value(userId),
            action: 'staff.pin_changed',
            entityType: 'staff',
            entityId: userId,
            detailsJson: Value(
              jsonEncode({'mustChangePinCleared': row.mustChangePin}),
            ),
            createdAt: Value(now),
          ),
        );
  });

  @override
  Future<List<String>> getBranchMemberships(String userId) async {
    final rows =
        await (_db.select(_db.userBranchMemberships)
              ..where((m) => m.userId.equals(userId))
              ..orderBy([(m) => OrderingTerm.asc(m.branchId)]))
            .get();
    return rows.map((row) => row.branchId).toList(growable: false);
  }

  @override
  Future<void> setBranchMemberships({
    required String userId,
    required List<String> branchIds,
  }) => _administer((session) async {
    final staff = await getStaffById(userId);
    if (staff == null) {
      throw StateError(l10n('الموظف غير متاح', 'Staff member is unavailable'));
    }
    await _requireOwner(session, staff.merchantId, staff.branchId);
    final unique = branchIds.where((b) => b.isNotEmpty).toSet().toList();
    if (unique.isNotEmpty) {
      final validBranches =
          await (_db.select(_db.branches)..where(
                (b) =>
                    b.merchantId.equals(staff.merchantId) & b.id.isIn(unique),
              ))
              .get();
      if (validBranches.length != unique.length) {
        throw StateError(
          l10n(
            'أحد الفروع المحددة لا يتبع النشاط التجاري',
            'One of the selected branches does not belong to this business',
          ),
        );
      }
    }
    final now = _now();
    await (_db.delete(
      _db.userBranchMemberships,
    )..where((m) => m.userId.equals(userId))).go();
    for (final branchId in unique) {
      await _db
          .into(_db.userBranchMemberships)
          .insert(
            UserBranchMembershipsCompanion.insert(
              userId: userId,
              merchantId: staff.merchantId,
              branchId: branchId,
              createdAt: Value(now),
            ),
          );
    }
    await (_db.update(_db.users)..where((u) => u.id.equals(userId))).write(
      UsersCompanion(branchId: Value(unique.isEmpty ? null : unique.first)),
    );
    await _db
        .into(_db.auditLogs)
        .insert(
          AuditLogsCompanion.insert(
            id: _uuid.v4(),
            merchantId: staff.merchantId,
            branchId: Value(session?.branchId ?? staff.branchId),
            userId: Value(session?.userId),
            action: 'staff.memberships_updated',
            entityType: 'staff',
            entityId: userId,
            detailsJson: Value(jsonEncode({'branchIds': unique})),
            createdAt: Value(now),
          ),
        );
  });

  @override
  Future<void> reenrollStaffMember({
    required String id,
    required UserRole role,
    required String newPin,
  }) => _administer((session) async {
    if (session == null || role == UserRole.owner) {
      throw StateError(
        l10n(
          'إعادة التسجيل تحتاج جلسة المالك ودورًا وظيفيًا للموظف',
          'Re-enrollment requires an owner session and a staff role',
        ),
      );
    }
    final staff = await getStaffById(id);
    if (staff == null || !staff.needsPinEnrollment) {
      throw StateError(
        l10n(
          'هذا الموظف لا يحتاج إلى إعادة تسجيل',
          'This staff member does not require re-enrollment',
        ),
      );
    }
    await _requireOwner(session, staff.merchantId, staff.branchId);
    _requirePinFormat(newPin);
    final verifier = await _sealPin(staff.merchantId, id, newPin);
    final changed =
        await (_db.update(
          _db.users,
        )..where((row) => row.id.equals(id) & row.pinHash.equals(''))).write(
          UsersCompanion(
            pinHash: Value(verifier),
            role: Value(role.name),
            isActive: const Value(true),
          ),
        );
    if (changed != 1) {
      throw StateError(
        l10n(
          'تغيّر حساب الموظف أثناء إعادة التسجيل',
          'Staff account changed during re-enrollment',
        ),
      );
    }
    await _db
        .into(_db.auditLogs)
        .insert(
          AuditLogsCompanion.insert(
            id: _uuid.v4(),
            merchantId: session.merchantId,
            branchId: Value(session.branchId),
            userId: Value(session.userId),
            action: 'staff_pin_reenrolled',
            entityType: 'staff',
            entityId: id,
            detailsJson: Value(
              jsonEncode({'role': role.name, 'deviceId': session.deviceId}),
            ),
          ),
        );
  });

  void _requirePinFormat(String pin) {
    if (!_isAllowedPin(pin)) {
      throw ArgumentError(
        l10n(
          'اختر رمزًا من أربعة أرقام مختلفًا عن الرمز الافتراضي',
          'Choose a 4-digit PIN different from the default',
        ),
      );
    }
  }

  Future<T> _administer<T>(Future<T> Function(StaffSession?) change) async {
    final readSession = _sessionForAdministration;
    final session = readSession?.call();
    if (readSession != null && session == null) {
      throw StateError(
        l10n(
          'إدارة الموظفين تحتاج جلسة المالك في هذا الفرع',
          'Staff management requires an owner session in this branch',
        ),
      );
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
      throw StateError(
        l10n(
          'إدارة الموظفين تحتاج جلسة المالك في هذا الفرع',
          'Staff management requires an owner session in this branch',
        ),
      );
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
      throw StateError(
        l10n(
          'جلسة المالك غير متاحة لإدارة الموظفين',
          'Owner session is unavailable for staff management',
        ),
      );
    }
    _verifyAdministrationSession(session);
  }

  void _verifyAdministrationSession(StaffSession? session) {
    if (session != null &&
        _sessionForAdministration?.call()?.id != session.id) {
      throw StateError(
        l10n(
          'تغيّرت جلسة المالك أثناء تعديل الموظف',
          'Owner session changed while updating staff',
        ),
      );
    }
  }

  @override
  Future<bool> verifyStaffPin({
    required String id,
    required String pin,
    String? merchantId,
    String? branchId,
  }) => _db.transaction(() async {
    final row = await (_db.select(
      _db.users,
    )..where((u) => u.id.equals(id))).getSingleOrNull();
    if (row == null ||
        !row.isActive ||
        row.disabledAt != null ||
        row.pinHash.isEmpty ||
        (merchantId != null && row.merchantId != merchantId)) {
      return false;
    }
    if (branchId != null) {
      final memberships =
          await (_db.select(_db.userBranchMemberships)..where(
                (m) =>
                    m.userId.equals(id) & m.merchantId.equals(row.merchantId),
              ))
              .get();
      final allowed = memberships.isNotEmpty
          ? memberships.any((m) => m.branchId == branchId)
          : (row.branchId != null &&
                row.branchId!.isNotEmpty &&
                row.branchId == branchId);
      if (!allowed) return false;
    }
    final scope = jsonEncode(['staff', id]);
    final failures = await _checkAttemptLimit(scope);
    final matches = await _matchesPin(row, pin);
    if (matches) await _upgradeLegacyPin(row, pin);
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
    User? approver;
    for (final user in users) {
      if (_safeRole(user.role).hierarchyLevel < minimumRole.hierarchyLevel) {
        continue;
      }
      if (!await _matchesPin(user, pin)) continue;
      if (approver != null) {
        approver = null;
        break;
      }
      approver = user;
    }
    if (approver != null) await _upgradeLegacyPin(approver, pin);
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

  UserProfile _mapUserToProfile(User row, {List<String> branchIds = const []}) {
    return UserProfile(
      id: row.id,
      merchantId: row.merchantId,
      branchId: row.branchId,
      name: row.name,
      role: _safeRole(row.role),
      isActive:
          row.isActive && row.disabledAt == null && row.pinHash.isNotEmpty,
      needsPinEnrollment: row.pinHash.isEmpty,
      mustChangePin: row.mustChangePin,
      branchIds: branchIds,
      createdAt: row.createdAt,
    );
  }
}
