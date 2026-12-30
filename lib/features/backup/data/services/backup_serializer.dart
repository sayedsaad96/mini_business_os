import 'package:drift/drift.dart';
import '../../../../core/database/app_database.dart';
import '../../../../core/l10n/app_locale_state.dart';
import '../../../auth/domain/models/app_capability.dart';
import '../../../auth/domain/services/staff_access_authorizer.dart';
import '../../domain/models/backup_manifest.dart';
import '../../domain/models/backup_package.dart';
import 'backup_value_serializer.dart';
import 'backup_recovery_journal.dart';

class BackupSerializer {
  final AppDatabase _db;
  final StaffAccessAuthorizer? _authorizer;

  BackupSerializer(this._db, {this._authorizer});

  /// Collects the full authorized merchant snapshot and builds a verifiable
  /// backup.
  ///
  /// Backup creation is owner-only: when an authorizer is attached, callers
  /// must hold [AppCapability.manageBackupRestore] for [merchantId] and
  /// [branchId] before any database tables are read.
  Future<BackupPackage> serialize({
    required String merchantId,
    String? branchId,
  }) async {
    await _authorizer?.requireCapability(
      AppCapability.manageBackupRestore,
      merchantId: merchantId,
      branchId: branchId,
    );
    return _db.transaction(() async {
    // 1. Fetch Merchant & Branch metadata
    final merchant = await (_db.select(_db.merchants)
          ..where((m) => m.id.equals(merchantId)))
        .getSingleOrNull();

    if (merchant == null) {
      throw StateError(
        l10n(
          'النشاط غير موجود لإنشاء النسخة.',
          'Business not found to create backup.',
        ),
      );
    }
    final merchantName = merchant.businessName;

    String? branchName;
    if (branchId != null) {
      final branch = await (_db.select(_db.branches)
            ..where((b) => b.id.equals(branchId) & b.merchantId.equals(merchantId)))
          .getSingleOrNull();
      if (branch == null) {
        throw StateError(
          l10n(
            'الفرع لا يتبع النشاط الحالي.',
            'Branch does not belong to the current business.',
          ),
        );
      }
      branchName = branch.name;
    }

    final data = <String, List<Map<String, dynamic>>>{};
    final entityCounts = <String, int>{};

    Future<void> collect<T extends Table, D extends DataClass>(
      TableInfo<T, D> table,
      String tableName,
      SimpleSelectStatement<T, D> query,
    ) async {
      final rows = await query.get();
      data[tableName] = rows
          .map((r) => r.toJson(serializer: const BackupValueSerializer()))
          .toList();
      entityCounts[tableName] = rows.length;
    }

    // 2. Query all tables in logical order
    await collect(_db.merchants, 'merchants',
        _db.select(_db.merchants)..where((t) => t.id.equals(merchantId)));
    await collect(_db.commercialRecords, 'commercialRecords',
        _db.select(_db.commercialRecords)..where((t) => t.merchantId.equals(merchantId)));
    await collect(_db.merchantSettings, 'merchantSettings',
        _db.select(_db.merchantSettings)..where((t) => t.merchantId.equals(merchantId)));
    await collect(_db.branches, 'branches',
        _db.select(_db.branches)..where((t) => t.merchantId.equals(merchantId)));
    await collect(_db.devices, 'devices',
        _db.select(_db.devices)..where((t) => t.merchantId.equals(merchantId)));
    await collect(_db.users, 'users',
        _db.select(_db.users)..where((t) => t.merchantId.equals(merchantId)));
    for (final user in data['users']!) {
      user.remove('pinHash');
    }
    await collect(_db.userBranchMemberships, 'userBranchMemberships',
        _db.select(_db.userBranchMemberships)..where((t) => t.merchantId.equals(merchantId)));
    await collect(_db.staffPolicyOverrides, 'staffPolicyOverrides',
        _db.select(_db.staffPolicyOverrides)..where((t) => t.merchantId.equals(merchantId)));
    await collect(_db.categories, 'categories',
        _db.select(_db.categories)..where((t) => t.merchantId.equals(merchantId)));
    await collect(_db.units, 'units',
        _db.select(_db.units)..where((t) => t.merchantId.equals(merchantId)));
    await collect(_db.products, 'products',
        _db.select(_db.products)..where((t) => t.merchantId.equals(merchantId)));
    await collect(_db.productUnits, 'productUnits',
        _db.select(_db.productUnits)..where(
          (row) => row.productId.isInQuery(
            _db.selectOnly(_db.products)
              ..addColumns([_db.products.id])
              ..where(_db.products.merchantId.equals(merchantId)),
          ),
        ));
    await collect(_db.stockLevels, 'stockLevels',
        _db.select(_db.stockLevels)..where((t) => t.merchantId.equals(merchantId)));
    // Restore inserts these movements in order to preserve the depletion evidence.
    await collect(
      _db.stockMovements,
      'stockMovements',
      _db.select(_db.stockMovements)
        ..where((t) => t.merchantId.equals(merchantId))
        ..orderBy([(t) => OrderingTerm.asc(t.rowId)]),
    );
    await collect(
      _db.stockCounts,
      'stockCounts',
      _db.select(_db.stockCounts)
        ..where((t) => t.merchantId.equals(merchantId)),
    );
    await collect(
      _db.stockCountItems,
      'stockCountItems',
      _db.select(_db.stockCountItems)..where(
        (t) => t.countId.isInQuery(
          _db.selectOnly(_db.stockCounts)
            ..addColumns([_db.stockCounts.id])
            ..where(_db.stockCounts.merchantId.equals(merchantId)),
        ),
      ),
    );
    await collect(
      _db.stockCountLocks,
      'stockCountLocks',
      _db.select(_db.stockCountLocks)
        ..where((t) => t.merchantId.equals(merchantId)),
    );
    await collect(
      _db.warehouses,
      'warehouses',
      _db.select(_db.warehouses)
        ..where((t) => t.merchantId.equals(merchantId)),
    );
    await collect(
      _db.warehouseStockLevels,
      'warehouseStockLevels',
      _db.select(_db.warehouseStockLevels)
        ..where((t) => t.merchantId.equals(merchantId)),
    );
    await collect(
      _db.warehouseTransfers,
      'warehouseTransfers',
      _db.select(_db.warehouseTransfers)
        ..where((t) => t.merchantId.equals(merchantId)),
    );
    await collect(
      _db.billOfMaterials,
      'billOfMaterials',
      _db.select(_db.billOfMaterials)
        ..where((t) => t.merchantId.equals(merchantId)),
    );
    await collect(
      _db.bomItems,
      'bomItems',
      _db.select(_db.bomItems)..where(
        (t) => t.bomId.isInQuery(
          _db.selectOnly(_db.billOfMaterials)
            ..addColumns([_db.billOfMaterials.id])
            ..where(_db.billOfMaterials.merchantId.equals(merchantId)),
        ),
      ),
    );
    await collect(
      _db.productionOrders,
      'productionOrders',
      _db.select(_db.productionOrders)
        ..where((t) => t.merchantId.equals(merchantId)),
    );
    await collect(
      _db.productionOrderMaterials,
      'productionOrderMaterials',
      _db.select(_db.productionOrderMaterials)..where(
        (t) => t.orderId.isInQuery(
          _db.selectOnly(_db.productionOrders)
            ..addColumns([_db.productionOrders.id])
            ..where(_db.productionOrders.merchantId.equals(merchantId)),
        ),
      ),
    );
    await collect(
      _db.productionOrderCosts,
      'productionOrderCosts',
      _db.select(_db.productionOrderCosts)..where(
        (t) => t.orderId.isInQuery(
          _db.selectOnly(_db.productionOrders)
            ..addColumns([_db.productionOrders.id])
            ..where(_db.productionOrders.merchantId.equals(merchantId)),
        ),
      ),
    );
    await collect(_db.customers, 'customers',
        _db.select(_db.customers)..where((t) => t.merchantId.equals(merchantId)));
    await collect(_db.suppliers, 'suppliers',
        _db.select(_db.suppliers)..where((t) => t.merchantId.equals(merchantId)));
    await collect(_db.moneyAccounts, 'moneyAccounts',
        _db.select(_db.moneyAccounts)..where((t) => t.merchantId.equals(merchantId)));
    await collect(_db.moneyAccountMovements, 'moneyAccountMovements',
        _db.select(_db.moneyAccountMovements)..where((t) => t.merchantId.equals(merchantId)));
    await collect(_db.paymentCheques, 'paymentCheques',
        _db.select(_db.paymentCheques)..where((t) => t.merchantId.equals(merchantId)));
    await collect(_db.partyTransactions, 'partyTransactions',
        _db.select(_db.partyTransactions)..where((t) => t.merchantId.equals(merchantId)));
    await collect(
      _db.paymentSchedules,
      'paymentSchedules',
      _db.select(_db.paymentSchedules)
        ..where((t) => t.merchantId.equals(merchantId)),
    );
    await collect(
      _db.paymentScheduleItems,
      'paymentScheduleItems',
      _db.select(_db.paymentScheduleItems)..where(
        (t) => t.scheduleId.isInQuery(
          _db.selectOnly(_db.paymentSchedules)
            ..addColumns([_db.paymentSchedules.id])
            ..where(_db.paymentSchedules.merchantId.equals(merchantId)),
        ),
      ),
    );
    await collect(
      _db.paymentAllocations,
      'paymentAllocations',
      _db.select(_db.paymentAllocations)
        ..where((t) => t.merchantId.equals(merchantId)),
    );
    await collect(_db.sales, 'sales',
        _db.select(_db.sales)..where((t) => t.merchantId.equals(merchantId)));
    await collect(_db.saleItems, 'saleItems',
      _db.select(_db.saleItems)..where((row) => row.saleId.isInQuery(
        _db.selectOnly(_db.sales)
          ..addColumns([_db.sales.id])
          ..where(_db.sales.merchantId.equals(merchantId)),
      )),
    );
    await collect(_db.payments, 'payments',
        _db.select(_db.payments)..where((t) => t.merchantId.equals(merchantId)));
    await collect(_db.purchases, 'purchases',
        _db.select(_db.purchases)..where((t) => t.merchantId.equals(merchantId)));
    await collect(_db.purchaseItems, 'purchaseItems',
      _db.select(_db.purchaseItems)..where((row) => row.purchaseId.isInQuery(
        _db.selectOnly(_db.purchases)
          ..addColumns([_db.purchases.id])
          ..where(_db.purchases.merchantId.equals(merchantId)),
      )),
    );
    await collect(_db.purchasePayments, 'purchasePayments',
        _db.select(_db.purchasePayments)..where((t) => t.merchantId.equals(merchantId)));
    await collect(_db.expenses, 'expenses',
        _db.select(_db.expenses)..where((t) => t.merchantId.equals(merchantId)));
    await collect(_db.moneyTransfers, 'moneyTransfers',
        _db.select(_db.moneyTransfers)..where((t) => t.merchantId.equals(merchantId)));
    await collect(_db.cashShifts, 'cashShifts',
        _db.select(_db.cashShifts)..where((t) => t.merchantId.equals(merchantId)));
    await collect(_db.returns, 'returns',
        _db.select(_db.returns)..where((t) => t.merchantId.equals(merchantId)));
    await collect(
      _db.returnItems,
      'returnItems',
      _db.select(_db.returnItems)
        ..where(
          (row) => row.returnId.isInQuery(
            _db.selectOnly(_db.returns)
              ..addColumns([_db.returns.id])
              ..where(_db.returns.merchantId.equals(merchantId)),
          ),
        )
        ..orderBy([(row) => OrderingTerm.asc(row.rowId)]),
    );
    await collect(_db.invoiceRevisions, 'invoiceRevisions',
        _db.select(_db.invoiceRevisions)..where((t) => t.merchantId.equals(merchantId)));
    await collect(_db.policyLimits, 'policyLimits',
        _db.select(_db.policyLimits)..where((t) => t.merchantId.equals(merchantId)));
    await collect(_db.approvalRequests, 'approvalRequests',
        _db.select(_db.approvalRequests)..where((t) => t.merchantId.equals(merchantId)));
    await collect(_db.auditLogs, 'auditLogs',
        _db.select(_db.auditLogs)..where((t) => t.merchantId.equals(merchantId)));
    final journal = await readBackupRecoveryJournal(_db, merchantId);
    data.addAll(journal);
    entityCounts.addAll(journal.map((table, rows) => MapEntry(table, rows.length)));

    // 3. Compute Checksum & capture watermark metadata when available.
    final activeDevices = (data['devices'] ?? const [])
        .where((row) => row['isActive'] == true)
        .toList();
    final activeDeviceId = activeDevices.length == 1
        ? activeDevices.single['id'] as String?
        : null;
    int? writerEpoch;
    int? lastDeviceSequence;
    if (activeDeviceId != null) {
      final matchingSequences = (journal['postingDeviceSequences'] ?? const [])
          .where((row) => row['deviceId'] == activeDeviceId)
          .toList();
      if (matchingSequences.isNotEmpty) {
        matchingSequences.sort(
          (a, b) => ((b['writerEpoch'] as num?)?.toInt() ?? 0).compareTo(
            (a['writerEpoch'] as num?)?.toInt() ?? 0,
          ),
        );
        final latest = matchingSequences.first;
        writerEpoch = (latest['writerEpoch'] as num?)?.toInt();
        lastDeviceSequence = (latest['lastSequence'] as num?)?.toInt();
      }
    }
    final checksum = BackupPackage.computeChecksum(data);

    final manifest = BackupManifest(
      merchantId: merchantId,
      merchantName: merchantName,
      branchId: branchId,
      branchName: branchName,
      createdAt: DateTime.now(),
      schemaVersion: BackupManifest.currentSchemaVersion,
      checksum: checksum,
      entityCounts: entityCounts,
      deviceId: activeDeviceId,
      writerEpoch: writerEpoch,
      lastDeviceSequence: lastDeviceSequence,
    );

    return BackupPackage(manifest: manifest, data: data);
    });
  }
}
