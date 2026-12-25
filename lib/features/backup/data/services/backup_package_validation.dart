import '../../domain/models/backup_manifest.dart';
import '../../domain/models/backup_package.dart';

const backupPortableTables = {
  'merchants',
  'merchantSettings',
  'branches',
  'devices',
  'users',
  'userBranchMemberships',
  'staffPolicyOverrides',
  'categories',
  'units',
  'products',
  'productUnits',
  'stockLevels',
  'stockMovements',
  'stockCounts',
  'stockCountItems',
  'stockCountLocks',
  'customers',
  'suppliers',
  'moneyAccounts',
  'moneyAccountMovements',
  'paymentCheques',
  'partyTransactions',
  'paymentSchedules',
  'paymentScheduleItems',
  'paymentAllocations',
  'sales',
  'saleItems',
  'payments',
  'purchases',
  'purchaseItems',
  'purchasePayments',
  'expenses',
  'moneyTransfers',
  'cashShifts',
  'returns',
  'returnItems',
  'invoiceRevisions',
  'policyLimits',
  'approvalRequests',
  'auditLogs',
  'syncOutbox',
  'documentCounters',
  'issuedDocumentNumbers',
  'postingReceipts',
  'postingDeviceSequences',
};

const _childTables = {
  'productUnits',
  'stockCountItems',
  'paymentScheduleItems',
  'saleItems',
  'purchaseItems',
  'returnItems',
};

void validateCurrentBackup(BackupPackage package) {
  final manifest = package.manifest;
  if (manifest.format != 'mbos_backup' ||
      manifest.version != 1 ||
      manifest.schemaVersion != BackupManifest.currentSchemaVersion ||
      !package.verifyChecksum()) {
    throw StateError('تعذّر التحقق من صيغة النسخة وسلامة البيانات.');
  }
  final data = package.data;
  final counts = manifest.entityCounts;
  if (data.length != backupPortableTables.length ||
      counts.length != backupPortableTables.length ||
      !data.keys.toSet().containsAll(backupPortableTables) ||
      backupPortableTables.any(
        (table) => counts[table] != data[table]!.length,
      )) {
    throw StateError(
      'جداول النسخة الاحتياطية غير مكتملة أو أعداد سجلاتها غير متطابقة.',
    );
  }
  final merchant = data['merchants']!.singleOrNull;
  if (merchant?['id'] != manifest.merchantId || manifest.merchantId.isEmpty) {
    throw StateError('النسخة الاحتياطية لا تتبع نشاطًا واحدًا صالحًا.');
  }
  for (final entry in data.entries) {
    if (entry.key == 'merchants' || _childTables.contains(entry.key)) continue;
    if (entry.value.any((row) => row['merchantId'] != manifest.merchantId)) {
      throw StateError('تحتوي النسخة على سجلات لنشاط مختلف.');
    }
  }
  final branch = manifest.branchId;
  if (branch != null && !data['branches']!.any((row) => row['id'] == branch)) {
    throw StateError('الفرع المحدد غير موجود في النسخة الاحتياطية.');
  }
  if (data['users']!.any((row) => row.containsKey('pinHash'))) {
    throw StateError('النسخة الاحتياطية تحتوي على بيانات اعتماد محلية.');
  }
}
