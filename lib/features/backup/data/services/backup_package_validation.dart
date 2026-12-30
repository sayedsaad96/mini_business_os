import 'dart:convert';
import '../../../../core/l10n/app_locale_state.dart';
import '../../../../core/database/tables/commercial_records_table.dart';
import '../../domain/models/backup_package.dart';

const backupPortableTables = {
  'commercialRecords',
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
  'warehouses',
  'warehouseStockLevels',
  'warehouseTransfers',
  'billOfMaterials',
  'bomItems',
  'productionOrders',
  'productionOrderMaterials',
  'productionOrderCosts',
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
  'bomItems',
  'productionOrderMaterials',
  'productionOrderCosts',
  'paymentScheduleItems',
  'saleItems',
  'purchaseItems',
  'returnItems',
};

void validateCurrentBackup(BackupPackage package) {
  final manifest = package.manifest;
  if (manifest.format != 'mbos_backup' ||
      manifest.version != 1 ||
      !manifest.hasRestorableSchema ||
      !package.verifyChecksum()) {
    throw StateError(
      l10n(
        'تعذّر التحقق من صيغة النسخة وسلامة البيانات.',
        'Could not verify the backup format and data integrity.',
      ),
    );
  }
  final data = package.data;
  final counts = manifest.entityCounts;
  final requiredTables = {...backupPortableTables};
  if (manifest.schemaVersion < 38) requiredTables.remove('commercialRecords');
  if (manifest.schemaVersion < 39) {
    requiredTables.removeAll(const {
      'warehouses',
      'warehouseStockLevels',
      'warehouseTransfers',
      'billOfMaterials',
      'bomItems',
      'productionOrders',
      'productionOrderMaterials',
      'productionOrderCosts',
    });
  }
  if (data.length != requiredTables.length ||
      counts.length != requiredTables.length ||
      !data.keys.toSet().containsAll(requiredTables) ||
      requiredTables.any(
        (table) => counts[table] != data[table]!.length,
      )) {
    throw StateError(
      l10n(
        'جداول النسخة الاحتياطية غير مكتملة أو أعداد سجلاتها غير متطابقة.',
        'Backup tables are incomplete or record counts do not match.',
      ),
    );
  }
  final merchant = data['merchants']!.singleOrNull;
  if (merchant?['id'] != manifest.merchantId || manifest.merchantId.isEmpty) {
    throw StateError(
      l10n(
        'النسخة الاحتياطية لا تتبع نشاطًا واحدًا صالحًا.',
        'The backup does not belong to a single valid business.',
      ),
    );
  }
  for (final entry in data.entries) {
    if (entry.key == 'merchants' || _childTables.contains(entry.key)) continue;
    if (entry.value.any((row) => row['merchantId'] != manifest.merchantId)) {
      throw StateError(
        l10n(
          'تحتوي النسخة على سجلات لنشاط مختلف.',
          'The backup contains records belonging to a different business.',
        ),
      );
    }
  }
  final branch = manifest.branchId;
  final branches = data['branches']!.map((r) => r['id']).toSet();
  for (final row in data['commercialRecords'] ?? const <Map<String,dynamic>>[]) {
    final payload = jsonDecode(row['payload'] as String);
    if (!branches.contains(row['branchId']) || !commercialRecordKinds.contains(row['kind']) ||
        payload is! Map || payload['id'] != row['id'] || (row['revision'] as int) < 1) {
      throw StateError('Invalid commercial backup record');
    }
  }
  _validateFabricReferences(data);
  if (branch != null && !data['branches']!.any((row) => row['id'] == branch)) {
    throw StateError(
      l10n(
        'الفرع المحدد غير موجود في النسخة الاحتياطية.',
        'The specified branch does not exist in the backup.',
      ),
    );
  }
  if (data['users']!.any((row) => row.containsKey('pinHash'))) {
    throw StateError(
      l10n(
        'النسخة الاحتياطية تحتوي على بيانات اعتماد محلية.',
        'The backup contains local credentials.',
      ),
    );
  }
}

void _validateFabricReferences(Map<String, List<Map<String, dynamic>>> data) {
  final records = data['commercialRecords'] ?? const [];
  const kinds = {'fabric_profiles','fabric_rolls','roll_movements'};
  if (!records.any((row) => kinds.contains(row['kind']))) {
    return;
  }

  final products = {for (final p in data['products']!) p['id']: p};
  final lines = {for (final line in data['saleItems']!) line['id']: line};
  final profiles = {
    for (final row in records)
      if (row['kind'] == 'fabric_profiles') (row['branchId'], row['id']),
  };
  final rolls = <(Object?, Object?, Object?)>{};
  final events = <Map<String,dynamic>>[];
  for (final row in records) {
    if (!kinds.contains(row['kind'])) {
      continue;
    }
    final payload = jsonDecode(row['payload'] as String) as Map<String,dynamic>;
    final id = payload['product_id'];
    final branch = row['branchId'];
    if (!profiles.contains((branch, id)) || products[id]?['branchId'] != branch) {
      throw StateError('Missing fabric profile or product');
    }
    switch (row['kind']) {
      case 'fabric_profiles':
        if (row['id'] != id || payload['unit_id'] != products[id]?['baseUnitId'] ||
            (payload['scale'] as int) <= 0 || (payload['revision'] as int) <= 0 ||
            (payload['threshold_raw'] as int) < 0 || (payload['movements'] as int) < 0) {
          throw StateError('Invalid fabric profile');
        }
      case 'fabric_rolls':
        final length = payload['remaining_raw'] as int;
        if (length < 0 || length > (payload['original_raw'] as int) ||
            (payload['version'] as int) < 1 || !rolls.add((branch, id, row['id']))) {
          throw StateError('Invalid fabric roll');
        }
      case 'roll_movements':
        events.add({...payload, 'branch': branch});
    }
  }
  for (final event in events) {
    if (event['kind'] == 'rejected') {
      continue;
    }
    final product = event['product_id'];
    final line = lines[event['sale_item_id']];
    if (!rolls.contains((event['branch'], product, event['roll_id'])) ||
        (event['kind'] != 'count' &&
         (line?['productId'] != product || line?['saleId'] != event['sale_id']))) {
      throw StateError('Unlinked roll movement');
    }
  }
}
