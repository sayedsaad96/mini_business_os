import 'dart:convert';

import 'package:drift/drift.dart';

import '../../../../core/database/app_database.dart';
import '../../../../core/l10n/app_locale_state.dart';
import '../../../auth/data/services/staff_pin_credentials.dart';
import '../../../auth/domain/models/staff_session.dart';
import '../../domain/models/backup_package.dart';

typedef PreparedBackupAccess = ({
  List<User> users,
  List<Device> devices,
  List<UserBranchMembership> memberships,
  List<StaffPolicyOverrideRow> staffPolicyOverrides,
  List<PolicyLimitRow> policyLimits,
  bool accessStatePreserved,
});

/// Returns true when local branch memberships, staff policy overrides, or role
/// policy limits differ from the corresponding rows in [package].
Future<bool> hasLocalAccessDifferences(
  AppDatabase db,
  BackupPackage package,
) async {
  final merchantId = package.manifest.merchantId;
  final data = package.data;
  final localMemberships = await (db.select(db.userBranchMemberships)
        ..where((row) => row.merchantId.equals(merchantId)))
      .get();
  final localOverrides = await (db.select(db.staffPolicyOverrides)
        ..where((row) => row.merchantId.equals(merchantId)))
      .get();
  final localPolicyLimits = await (db.select(db.policyLimits)
        ..where((row) => row.merchantId.equals(merchantId)))
      .get();

  final incomingMemberships = package.manifest.schemaVersion >= 35
      ? (data['userBranchMemberships'] ?? const [])
            .map(UserBranchMembership.fromJson)
            .toList()
      : const <UserBranchMembership>[];
  final incomingOverrides = package.manifest.schemaVersion >= 35
      ? (data['staffPolicyOverrides'] ?? const [])
            .map(StaffPolicyOverrideRow.fromJson)
            .toList()
      : const <StaffPolicyOverrideRow>[];
  final incomingPolicyLimits = (data['policyLimits'] ?? const [])
      .map(PolicyLimitRow.fromJson)
      .toList();

  return _membershipKeys(localMemberships) !=
          _membershipKeys(incomingMemberships) ||
      _overrideFingerprint(localOverrides) !=
          _overrideFingerprint(incomingOverrides) ||
      _policyLimitFingerprint(localPolicyLimits) !=
          _policyLimitFingerprint(incomingPolicyLimits);
}

String _membershipKeys(List<UserBranchMembership> rows) {
  final keys = rows.map((m) => '${m.userId}:${m.branchId}').toList()..sort();
  return jsonEncode(keys);
}

String _overrideFingerprint(List<StaffPolicyOverrideRow> rows) {
  final normalized = rows
      .map(
        (o) => [
          o.userId,
          o.maxDiscountPercent,
          o.maxRefundAmountCents,
          o.maxExpenseAmountCents,
          o.maxShiftVarianceCents,
          o.emergencyManagerCapPercent,
          o.canEditPrice,
          o.canCancelInvoice,
          o.policyVersion,
        ],
      )
      .toList()
    ..sort((a, b) => (a[0] as String).compareTo(b[0] as String));
  return jsonEncode(normalized);
}

String _policyLimitFingerprint(List<PolicyLimitRow> rows) {
  final normalized = rows
      .map(
        (p) => [
          p.role,
          p.maxDiscountPercent,
          p.maxRefundAmountCents,
          p.maxExpenseAmountCents,
          p.maxShiftVarianceCents,
          p.emergencyManagerCapPercent,
          p.canEditPrice,
          p.canCancelInvoice,
        ],
      )
      .toList()
    ..sort((a, b) => (a[0] as String).compareTo(b[0] as String));
  return jsonEncode(normalized);
}

bool _usersDiffer(User local, User incoming) {
  return local.branchId != incoming.branchId ||
      local.role != incoming.role ||
      local.isActive != incoming.isActive ||
      local.disabledAt?.toUtc() != incoming.disabledAt?.toUtc() ||
      local.mustChangePin != incoming.mustChangePin ||
      local.policyVersion != incoming.policyVersion;
}

class BackupLocalAccess {
  const BackupLocalAccess(this._db, this._credentials);

  final AppDatabase _db;
  final StaffPinCredentials _credentials;

  Future<PreparedBackupAccess> prepare(
    BackupPackage package, {
    required List<Branch> branches,
    StaffSession? restoringOwner,
  }) async {
    final data = package.data;
    final users = (data['users'] ?? const [])
        .map(
          (row) => User.fromJson({
            ...row,
            'pinHash': '',
            if (package.manifest.schemaVersion < 34) ...{
              'disabledAt': null,
              'policyVersion': 1,
            },
            if (package.manifest.schemaVersion < 35) ...{
              'mustChangePin': false,
              'pinUpdatedAt': null,
            },
          }),
        )
        .toList();
    final devices = (data['devices'] ?? const []).map(Device.fromJson).toList();
    final incomingMemberships = package.manifest.schemaVersion >= 35
        ? (data['userBranchMemberships'] ?? const [])
              .map(UserBranchMembership.fromJson)
              .toList()
        : const <UserBranchMembership>[];
    final incomingOverrides = package.manifest.schemaVersion >= 35
        ? (data['staffPolicyOverrides'] ?? const [])
              .map(StaffPolicyOverrideRow.fromJson)
              .toList()
        : const <StaffPolicyOverrideRow>[];
    final incomingPolicyLimits = (data['policyLimits'] ?? const [])
        .map(PolicyLimitRow.fromJson)
        .toList();

    final currentDevices =
        await (_db.select(_db.devices)
              ..where((device) => device.isActive.equals(true))
              ..limit(2))
            .get();
    final sourceDevices = devices.where((device) => device.isActive);
    if (restoringOwner == null &&
        currentDevices.isEmpty &&
        sourceDevices.isEmpty &&
        users.isEmpty) {
      return (
        users: users,
        devices: devices,
        memberships: incomingMemberships,
        staffPolicyOverrides: incomingOverrides,
        policyLimits: incomingPolicyLimits,
        accessStatePreserved: false,
      );
    }

    final current = currentDevices.singleOrNull;
    final source = sourceDevices.singleOrNull;
    final merchantId = package.manifest.merchantId;
    final activeBranchId = current?.branchId;
    if (current == null ||
        source == null ||
        activeBranchId == null ||
        current.id != source.id ||
        current.merchantId != merchantId ||
        source.merchantId != merchantId ||
        source.branchId != activeBranchId ||
        !branches.any(
          (branch) =>
              branch.id == activeBranchId &&
              branch.merchantId == merchantId &&
              branch.status == 'active',
        )) {
      throw StateError(
        l10n(
          'تحتاج استعادة هذه النسخة إلى الجهاز المسجّل للفرع.',
          'Restoring this backup requires the branch registered device.',
        ),
      );
    }

    final localBranch =
        await (_db.select(_db.branches)..where(
              (branch) =>
                  branch.id.equals(activeBranchId) &
                  branch.merchantId.equals(merchantId) &
                  branch.status.equals('active'),
            ))
            .getSingleOrNull();
    if (localBranch == null) {
      throw StateError(
        l10n(
          'الفرع المسجل على الجهاز غير نشط.',
          'The branch registered on this device is inactive.',
        ),
      );
    }

    final localUsers = await (_db.select(
      _db.users,
    )..where((user) => user.merchantId.equals(merchantId))).get();
    final localById = {for (final user in localUsers) user.id: user};
    final preservedUserIds = <String>{};
    var usersPreserved = false;
    final staff = users.map((incoming) {
      final local = localById[incoming.id];
      if (local != null &&
          local.merchantId == incoming.merchantId &&
          local.branchId == incoming.branchId) {
        // Restore business history without rolling back local roles or credentials.
        preservedUserIds.add(local.id);
        if (_usersDiffer(local, incoming)) {
          usersPreserved = true;
        }
        return local;
      }
      if (incoming.isActive) {
        usersPreserved = true;
      }
      return incoming.copyWith(isActive: false);
    }).toList();

    final restoredBranchIds = branches
        .where((branch) => branch.merchantId == merchantId)
        .map((branch) => branch.id)
        .toSet();
    // Local credentials and staff created after the snapshot must survive
    // the table rebuild. Never attach them to a different branch.
    final snapshotIds = users.map((user) => user.id).toSet();
    for (final local in localUsers) {
      if (snapshotIds.contains(local.id)) continue;
      if (local.branchId != null && !restoredBranchIds.contains(local.branchId)) {
        throw StateError(
          l10n(
            'النسخة لا تشمل فرع أحد الموظفين الحاليين. اختر نسخة أحدث.',
            'This backup lacks a current staff branch. Choose a newer backup.',
          ),
        );
      }
      staff.add(local);
      preservedUserIds.add(local.id);
      usersPreserved = true;
    }
    final localMemberships = await (_db.select(_db.userBranchMemberships)
          ..where((row) => row.merchantId.equals(merchantId)))
        .get();
    final preservedMemberships = localMemberships
        .where(
          (membership) =>
              preservedUserIds.contains(membership.userId) &&
              restoredBranchIds.contains(membership.branchId),
        )
        .toList();

    final localOverrides = await (_db.select(_db.staffPolicyOverrides)
          ..where((row) => row.merchantId.equals(merchantId)))
        .get();
    final preservedOverrides = localOverrides
        .where((override) => preservedUserIds.contains(override.userId))
        .toList();

    final preservedPolicyLimits = await (_db.select(_db.policyLimits)
          ..where((row) => row.merchantId.equals(merchantId)))
        .get();

    final accessStatePreserved =
        usersPreserved ||
        _membershipKeys(preservedMemberships) !=
            _membershipKeys(incomingMemberships) ||
        _overrideFingerprint(preservedOverrides) !=
            _overrideFingerprint(incomingOverrides) ||
        _policyLimitFingerprint(preservedPolicyLimits) !=
            _policyLimitFingerprint(incomingPolicyLimits);

    final owners = staff.where(
      (user) =>
          user.isActive &&
          user.role == 'owner' &&
          user.branchId == activeBranchId &&
          (StaffPinCredentials.isModern(user.pinHash) ||
              StaffPinCredentials.isLegacy(user.pinHash)),
    );
    if (owners.isEmpty) {
      throw StateError(
        l10n(
          'لا يمكن استعادة النسخة من دون حساب مالك محلي صالح لهذا الفرع.',
          'Cannot restore the backup without a valid local owner account for this branch.',
        ),
      );
    }
    if (restoringOwner != null &&
        (restoringOwner.merchantId != merchantId ||
            restoringOwner.branchId != activeBranchId ||
            restoringOwner.deviceId != current.id ||
            !owners.any((owner) => owner.id == restoringOwner.userId))) {
      throw StateError(
        l10n(
          'استعادة النسخة تحتاج جلسة مالك الفرع على هذا الجهاز.',
          'Restoring the backup requires a branch owner session on this device.',
        ),
      );
    }
    if (staff.any(
      (user) => user.isActive && StaffPinCredentials.isModern(user.pinHash),
    )) {
      await _credentials.requireExistingSecret();
    }
    return (
      users: staff,
      devices: devices
          .map(
            (device) => device.id == current.id
                ? current
                : device.copyWith(isActive: false),
          )
          .toList(),
      memberships: preservedMemberships,
      staffPolicyOverrides: preservedOverrides,
      policyLimits: preservedPolicyLimits,
      accessStatePreserved: accessStatePreserved,
    );
  }
}
