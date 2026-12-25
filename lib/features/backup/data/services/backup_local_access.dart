import 'package:drift/drift.dart';

import '../../../../core/database/app_database.dart';
import '../../../auth/data/services/staff_pin_credentials.dart';
import '../../../auth/domain/models/staff_session.dart';
import '../../domain/models/backup_package.dart';

class BackupLocalAccess {
  const BackupLocalAccess(this._db, this._credentials);

  final AppDatabase _db;
  final StaffPinCredentials _credentials;

  Future<({List<User> users, List<Device> devices})> prepare(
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
      return (users: users, devices: devices);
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
      throw StateError('تحتاج استعادة هذه النسخة إلى الجهاز المسجّل للفرع.');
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
      throw StateError('الفرع المسجل على الجهاز غير نشط.');
    }

    final localUsers = await (_db.select(
      _db.users,
    )..where((user) => user.merchantId.equals(merchantId))).get();
    final localById = {for (final user in localUsers) user.id: user};
    final staff = users.map((incoming) {
      final local = localById[incoming.id];
      if (local != null &&
          local.merchantId == incoming.merchantId &&
          local.branchId == incoming.branchId) {
        // Restore business history without rolling back local roles or credentials.
        return local;
      }
      return incoming.copyWith(isActive: false);
    }).toList();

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
        'لا يمكن استعادة النسخة من دون حساب مالك محلي صالح لهذا الفرع.',
      );
    }
    if (restoringOwner != null &&
        (restoringOwner.merchantId != merchantId ||
            restoringOwner.branchId != activeBranchId ||
            restoringOwner.deviceId != current.id ||
            !owners.any((owner) => owner.id == restoringOwner.userId))) {
      throw StateError('استعادة النسخة تحتاج جلسة مالك الفرع على هذا الجهاز.');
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
    );
  }
}
