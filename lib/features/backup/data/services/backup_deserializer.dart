import 'dart:convert';

import 'package:drift/drift.dart' show Value;
import 'package:uuid/uuid.dart';

import '../../../../core/config/server_config.dart';
import '../../../../core/database/app_database.dart';
import '../../../../core/l10n/app_locale_state.dart';
import '../../../../core/time/business_time_zone.dart';
import '../../../auth/data/services/staff_pin_credentials.dart';
import '../../../auth/domain/models/staff_session.dart';
import '../../domain/models/backup_manifest.dart';
import '../../domain/models/backup_package.dart';
import 'backup_local_access.dart';
import 'backup_invoice_line_amounts.dart';
import 'backup_return_line_tax.dart';
import 'backup_invoice_revisions.dart';
import 'backup_sale_return_price_credits.dart';
import 'backup_value_serializer.dart';
import 'backup_package_validation.dart';
import 'backup_recovery_journal.dart';

Branch _readBranch(Map<String, dynamic> row, int schemaVersion) {
  final zone = row['businessTimeZone'] ??
      (schemaVersion < 32 ? BusinessTimeZone.defaultId : null);
  if (zone is! String || !BusinessTimeZone.isKnown(zone)) {
    throw StateError(
      l10n(
        'المنطقة الزمنية للفرع في النسخة الاحتياطية غير صالحة.',
        'The branch time zone in the backup is invalid.',
      ),
    );
  }
  return Branch.fromJson({...row, 'businessTimeZone': zone});
}

class BackupDeserializer {
  final AppDatabase _db;
  final BackupLocalAccess _localAccess;
  final StaffSession? Function()? _currentSession;
  final bool Function() _isCloudConfigured;

  static const restoreReconciliationRequiredKey =
      'restore_reconciliation_required';
  static const restoreBackupWatermarkKey = 'restore_backup_watermark';

  BackupDeserializer(
    AppDatabase db, {
    required StaffSession? Function() currentSession,
    StaffPinCredentials? credentials,
    bool Function()? isCloudConfigured,
  }) : this._(
         db,
         currentSession,
         credentials,
         isCloudConfigured ?? (() => isServerConfigured),
       );

  BackupDeserializer.forTesting(
    AppDatabase db, {
    StaffPinCredentials? credentials,
    bool Function()? isCloudConfigured,
  }) : this._(
         db,
         null,
         credentials,
         isCloudConfigured ?? (() => false),
       );

  BackupDeserializer._(
    this._db,
    this._currentSession,
    StaffPinCredentials? credentials,
    this._isCloudConfigured,
  ) : _localAccess = BackupLocalAccess(_db, credentials ?? StaffPinCredentials());

  Future<bool> _isCloudLinkedBranch() async {
    if (_isCloudConfigured()) return true;
    final rows = await (_db.select(_db.syncMeta)
          ..where(
            (row) => row.key.isIn(const [
              'device_status',
              'server_time',
              'last_sync_at',
              restoreReconciliationRequiredKey,
            ]),
          )
          ..limit(1))
        .get();
    return rows.isNotEmpty;
  }

  /// Atomically restores all database tables from the provided BackupPackage
  Future<void> restore(
    BackupPackage package, {
    bool? requireCloudReconciliation,
  }) async {
    final session = _currentSession?.call();
    if (_currentSession != null && session == null) {
      throw StateError(
        l10n(
          'سجّل الدخول بحساب المالك لاستعادة النسخة.',
          'Sign in with an owner account to restore the backup.',
        ),
      );
    }
    // 1. Verify Checksum integrity before touching database
    if (!package.verifyChecksum()) {
      throw StateError(
        l10n(
          'فشل التحقق من سلامة النسخة الاحتياطية: البصمة الرقمية غير متطابقة.',
          'Backup integrity verification failed: checksum mismatch.',
        ),
      );
    }

    final data = package.data;
    if (package.manifest.format != 'mbos_backup' ||
        package.manifest.version != 1 ||
        package.manifest.schemaVersion < 1 ||
        package.manifest.schemaVersion > BackupManifest.currentSchemaVersion) {
      throw StateError(
        l10n(
          'النسخة الاحتياطية تحتاج إصدارًا أحدث من التطبيق.',
          'This backup requires a newer version of the app.',
        ),
      );
    }
    if (package.manifest.hasRestorableSchema) {
      validateCurrentBackup(package);
    }
    if (package.manifest.schemaVersion >= 6 &&
        !{
          'stockCounts',
          'stockCountItems',
          'stockCountLocks',
        }.every(data.containsKey)) {
      throw StateError('Stock count data is incomplete.');
    }
    if (package.manifest.schemaVersion >= 7 && !data.containsKey('moneyAccountMovements')) {
      throw StateError('Money account movement data is incomplete.');
    }
    if (package.manifest.schemaVersion >= 10 &&
        !{
          'paymentSchedules',
          'paymentScheduleItems',
          'paymentAllocations',
        }.every(data.containsKey)) {
      throw StateError('Payment allocation data is incomplete.');
    }
    if (package.manifest.schemaVersion >= 11 && !data.containsKey('paymentCheques')) {
      throw StateError('Payment cheque data is incomplete.');
    }
    final invoiceRevisions = readBackupInvoiceRevisions(package);
    final branches = (data['branches'] ?? const [])
        .map((row) => _readBranch(row, package.manifest.schemaVersion))
        .toList();
    validateBackupInvoiceLineAmounts(package);
    final returnLines = readBackupReturnLines(package);
    validateBackupSaleReturnPriceCredits(package, invoiceRevisions, returnLines);
    const stockSerializer = BackupValueSerializer();
    final legacyCatalog = package.manifest.schemaVersion < 9;

    // 2. Execute within an atomic transaction
    await _db.transaction(() async {
      final needsCloudReconciliation =
          requireCloudReconciliation ?? await _isCloudLinkedBranch();
      final localMerchants = await _db.select(_db.merchants).get();
      if (localMerchants.any((row) => row.id != package.manifest.merchantId) ||
          (session != null &&
              package.manifest.branchId != null &&
              session.branchId != package.manifest.branchId)) {
        throw StateError(
          l10n(
            'النسخة الاحتياطية خارج نطاق النشاط أو الفرع الحالي.',
            'The backup is outside the current business or branch scope.',
          ),
        );
      }
      await requireMatchingBackupJournal(_db, package);
      // Earlier backups with the same schema can predate roll enrolment.
      // Never let restoring one silently switch tracked items to aggregate sales.
      final enrolled = await (_db.select(_db.commercialRecords)
            ..where((r) => r.kind.equals('fabric_profiles')))
          .get();
      if (enrolled.isNotEmpty) {
        final saved = {
          for (final r in data['commercialRecords'] ?? const [])
            if (r['kind'] == 'fabric_profiles') (r['branchId'], r['id']),
        };
        if (enrolled.any((r) => !saved.contains((r.branchId, r.id)))) {
          throw StateError(l10n(
            'النسخة تسبق تفعيل تتبع اللفات. اختر نسخة أحدث.',
            'Backup predates roll tracking. Choose a newer backup.',
          ));
        }
      }
      if (package.manifest.schemaVersion < 38 &&
          (await (_db.select(_db.commercialRecords)..limit(1)).get()).isNotEmpty) {
        throw StateError(l10n('النسخة أقدم من سجلات المزايا الحالية. استعدها على جهاز فارغ.',
            'This older backup lacks commercial records. Restore to a clean device.'));
      }
      final access = await _localAccess.prepare(
        package,
        branches: branches,
        restoringOwner: session,
      );
      // Grants are tied to the exact local draft and are invalid after a restore.
      await _db.delete(_db.postingApprovals).go();
      // Step A: Clear all tables in child-to-parent order
      await _db.delete(_db.commercialRecords).go();
      await _db.delete(_db.productionOrderCosts).go();
      await _db.delete(_db.productionOrderMaterials).go();
      await _db.delete(_db.productionOrders).go();
      await _db.delete(_db.bomItems).go();
      await _db.delete(_db.billOfMaterials).go();
      await _db.delete(_db.warehouseTransfers).go();
      await _db.delete(_db.warehouseStockLevels).go();
      await _db.delete(_db.warehouses).go();
      await _db.delete(_db.invoiceRevisions).go();
      await _db.delete(_db.paymentCheques).go();
      await _db.delete(_db.paymentAllocations).go();
      await _db.delete(_db.paymentScheduleItems).go();
      await _db.delete(_db.paymentSchedules).go();
      await _db.delete(_db.moneyAccountMovements).go();
      await _db.delete(_db.returnItems).go();
      await _db.delete(_db.returns).go();
      await _db.delete(_db.purchaseItems).go();
      await _db.delete(_db.purchasePayments).go();
      await _db.delete(_db.purchases).go();
      await _db.delete(_db.saleItems).go();
      await _db.delete(_db.payments).go();
      await _db.delete(_db.sales).go();
      await _db.delete(_db.partyTransactions).go();
      await _db.delete(_db.stockCountLocks).go();
      await _db.delete(_db.stockCountItems).go();
      await _db.delete(_db.stockCounts).go();
      await _db.delete(_db.stockMovements).go();
      await _db.delete(_db.stockLevels).go();
      await _db.delete(_db.productUnits).go();
      await _db.delete(_db.products).go();
      await _db.delete(_db.units).go();
      await _db.delete(_db.categories).go();
      await _db.delete(_db.expenses).go();
      await _db.delete(_db.moneyTransfers).go();
      await _db.delete(_db.cashShifts).go();
      await _db.delete(_db.moneyAccounts).go();
      await _db.delete(_db.customers).go();
      await _db.delete(_db.suppliers).go();
      await _db.delete(_db.policyLimits).go();
      await _db.delete(_db.approvalRequests).go();
      await _db.delete(_db.auditLogs).go();
      await _db.delete(_db.staffPolicyOverrides).go();
      await _db.delete(_db.userBranchMemberships).go();
      await _db.delete(_db.users).go();
      await _db.delete(_db.devices).go();
      await _db.delete(_db.branches).go();
      await _db.delete(_db.merchantSettings).go();
      await _db.delete(_db.merchants).go();

      // Step B: Insert all tables in parent-to-child order using batch
      await _db.batch((batch) {
        // Tenants
        if (data.containsKey('merchants')) {
          final rows = data['merchants']!.map((r) => Merchant.fromJson(r));
          batch.insertAll(_db.merchants, rows);
        }
        if (package.manifest.schemaVersion >= 37 &&
            data.containsKey('merchantSettings')) {
          batch.insertAll(
            _db.merchantSettings,
            data['merchantSettings']!.map(
              (r) => MerchantSettingRow.fromJson(
                package.manifest.schemaVersion < 39
                    ? {
                        ...r,
                        'manufacturingEnabled': false,
                        'multiWarehouseEnabled': false,
                      }
                    : r,
              ),
            ),
          );
        }
        batch.insertAll(_db.branches, branches);
        if (package.manifest.schemaVersion >= 39 &&
            data.containsKey('warehouses')) {
          batch.insertAll(
            _db.warehouses,
            data['warehouses']!.map((r) => WarehouseEntry.fromJson(r)),
          );
        }
        if (package.manifest.schemaVersion >= 38) {
          batch.insertAll(_db.commercialRecords,
              data['commercialRecords']!.map((row) => CommercialRecord.fromJson(
                row, serializer: const BackupValueSerializer())));
        }
        batch.insertAll(_db.devices, access.devices);
        batch.insertAll(_db.users, access.users);
        batch.insertAll(_db.userBranchMemberships, access.memberships);
        batch.insertAll(
          _db.staffPolicyOverrides,
          access.staffPolicyOverrides,
        );

        // Catalogs
        if (data.containsKey('categories')) {
          final rows = data['categories']!.map((r) => CategoryEntry.fromJson(
            legacyCatalog ? {...r, 'branchId': null} : r,
          ));
          batch.insertAll(_db.categories, rows);
        }
        if (data.containsKey('units')) {
          final rows = data['units']!.map((r) => UnitEntry.fromJson(
            legacyCatalog ? {...r, 'branchId': null, 'legacySourceId': null} : r,
          ));
          batch.insertAll(_db.units, rows);
        }
        if (data.containsKey('products')) {
          final rows = data['products']!.map(
            (r) => ProductEntry.fromJson(
              {
                ...r,
                if (legacyCatalog) 'branchId': null,
                if (package.manifest.schemaVersion < 37) 'isTaxable': true,
                if (package.manifest.schemaVersion < 39) ...{
                  'itemType': 'finished_good',
                  'isSellable': true,
                  'reorderLevelValue': null,
                },
              },
              serializer: stockSerializer,
            ),
          );
          batch.insertAll(_db.products, rows);
        }
        if (data.containsKey('productUnits')) {
          final rows =
              data['productUnits']!.map((r) => ProductUnitEntry.fromJson(r));
          batch.insertAll(_db.productUnits, rows);
        }

        // Parties & Accounts
        if (data.containsKey('customers')) {
          final rows = data['customers']!.map((r) => CustomerEntry.fromJson(
                package.manifest.schemaVersion < 8
                    ? {...r, 'branchId': null, 'isWalkIn': false}
                    : r,
              ));
          batch.insertAll(_db.customers, rows);
        }
        if (data.containsKey('suppliers')) {
          final rows = data['suppliers']!.map((r) => SupplierEntry.fromJson(
                package.manifest.schemaVersion < 8 ? {...r, 'branchId': null} : r,
              ));
          batch.insertAll(_db.suppliers, rows);
        }
        if (data.containsKey('moneyAccounts')) {
          final rows =
              data['moneyAccounts']!.map((r) => MoneyAccountEntry.fromJson(r));
          batch.insertAll(_db.moneyAccounts, rows);
        }

        if (data.containsKey('moneyAccountMovements')) {
          batch.insertAll(_db.moneyAccountMovements,
              data['moneyAccountMovements']!.map((r) => MoneyAccountMovementEntry.fromJson(r)));
        }

        // Stock
        if (data.containsKey('stockLevels')) {
          final rows = data['stockLevels']!.map((row) {
            final json = package.manifest.schemaVersion < 5
                ? {
                    ...row,
                    'needsValuationReview': stockSerializer.fromJson<BigInt>(
                      row['currentQuantityValue'],
                    ) != BigInt.zero,
                  }
                : row;
            return StockLevelEntry.fromJson(json, serializer: stockSerializer);
          });
          batch.insertAll(_db.stockLevels, rows);
        }
        if (data.containsKey('stockMovements')) {
          final rows = data['stockMovements']!.map(
            (r) => StockMovementEntry.fromJson(
              package.manifest.schemaVersion < 39
                  ? {...r, 'warehouseId': null}
                  : r,
              serializer: stockSerializer,
            ),
          );
          batch.insertAll(_db.stockMovements, rows);
        }
        if (package.manifest.schemaVersion >= 39) {
          if (data.containsKey('warehouseStockLevels')) {
            batch.insertAll(
              _db.warehouseStockLevels,
              data['warehouseStockLevels']!.map(
                (r) => WarehouseStockLevelEntry.fromJson(
                  r,
                  serializer: stockSerializer,
                ),
              ),
            );
          }
          if (data.containsKey('warehouseTransfers')) {
            batch.insertAll(
              _db.warehouseTransfers,
              data['warehouseTransfers']!.map(
                (r) => WarehouseTransferEntry.fromJson(
                  r,
                  serializer: stockSerializer,
                ),
              ),
            );
          }
          if (data.containsKey('billOfMaterials')) {
            batch.insertAll(
              _db.billOfMaterials,
              data['billOfMaterials']!.map(
                (r) => BomEntry.fromJson(r, serializer: stockSerializer),
              ),
            );
          }
          if (data.containsKey('bomItems')) {
            batch.insertAll(
              _db.bomItems,
              data['bomItems']!.map(
                (r) => BomItemEntry.fromJson(r, serializer: stockSerializer),
              ),
            );
          }
        }

        if (data.containsKey('stockCounts')) {
          batch.insertAll(
            _db.stockCounts,
            data['stockCounts']!.map(
              (r) => StockCountEntry.fromJson(r, serializer: stockSerializer),
            ),
          );
        }
        if (data.containsKey('stockCountItems')) {
          batch.insertAll(
            _db.stockCountItems,
            data['stockCountItems']!.map(
              (r) =>
                  StockCountItemEntry.fromJson(r, serializer: stockSerializer),
            ),
          );
        }
        if (data.containsKey('stockCountLocks')) {
          batch.insertAll(
            _db.stockCountLocks,
            data['stockCountLocks']!.map(
              (r) =>
                  StockCountLockEntry.fromJson(r, serializer: stockSerializer),
            ),
          );
        }

        // Sales & Invoices
        if (data.containsKey('sales')) {
          final rows = data['sales']!.map((r) => SaleEntry.fromJson(r));
          batch.insertAll(_db.sales, rows);
        }
        if (data.containsKey('saleItems')) {
          final rows = data['saleItems']!.map((r) => SaleItemEntry.fromJson(
            backupInvoiceLine(r, package.manifest.schemaVersion),
            serializer: stockSerializer,
          ));
          batch.insertAll(_db.saleItems, rows);
        }
        if (data.containsKey('payments')) {
          final rows = data['payments']!.map((r) => PaymentEntry.fromJson(r));
          batch.insertAll(_db.payments, rows);
        }

        // Purchases
        if (data.containsKey('purchases')) {
          final rows = data['purchases']!.map((r) => PurchaseEntry.fromJson(r));
          batch.insertAll(_db.purchases, rows);
        }
        if (data.containsKey('purchaseItems')) {
          final rows = data['purchaseItems']!.map((r) => PurchaseItemEntry.fromJson(
            backupInvoiceLine(r, package.manifest.schemaVersion),
          ));
          batch.insertAll(_db.purchaseItems, rows);
        }
        if (data.containsKey('purchasePayments')) {
          final rows = data['purchasePayments']!
              .map((r) => PurchasePaymentEntry.fromJson(r));
          batch.insertAll(_db.purchasePayments, rows);
        }

        // Financials & Shifts
        if (data.containsKey('expenses')) {
          final rows = data['expenses']!.map((r) => ExpenseEntry.fromJson(r));
          batch.insertAll(_db.expenses, rows);
        }
        if (package.manifest.schemaVersion >= 39) {
          if (data.containsKey('productionOrders')) {
            batch.insertAll(
              _db.productionOrders,
              data['productionOrders']!.map(
                (r) => ProductionOrderEntry.fromJson(
                  r,
                  serializer: stockSerializer,
                ),
              ),
            );
          }
          if (data.containsKey('productionOrderMaterials')) {
            batch.insertAll(
              _db.productionOrderMaterials,
              data['productionOrderMaterials']!.map(
                (r) => ProductionOrderMaterialEntry.fromJson(
                  r,
                  serializer: stockSerializer,
                ),
              ),
            );
          }
          if (data.containsKey('productionOrderCosts')) {
            batch.insertAll(
              _db.productionOrderCosts,
              data['productionOrderCosts']!.map(
                (r) => ProductionOrderCostEntry.fromJson(
                  r,
                  serializer: stockSerializer,
                ),
              ),
            );
          }
        }
        if (data.containsKey('moneyTransfers')) {
          final rows =
              data['moneyTransfers']!.map((r) => MoneyTransferEntry.fromJson(r));
          batch.insertAll(_db.moneyTransfers, rows);
        }
        if (data.containsKey('cashShifts')) {
          final rows =
              data['cashShifts']!.map((r) => CashShiftEntry.fromJson(r));
          batch.insertAll(_db.cashShifts, rows);
        }
        if (data.containsKey('partyTransactions')) {
          final rows = data['partyTransactions']!.map(
            (r) => PartyTransactionEntry.fromJson(
              package.manifest.schemaVersion < 10
                  ? {...r, 'paymentRequestHash': null}
                  : r,
            ),
          );
          batch.insertAll(_db.partyTransactions, rows);
        }
        if (package.manifest.schemaVersion >= 11) {
          batch.insertAll(_db.paymentCheques, data['paymentCheques']!.map((r) => PaymentChequeEntry.fromJson(r)));
        }
        if (package.manifest.schemaVersion >= 10 &&
            data.containsKey('paymentSchedules')) {
          batch.insertAll(
            _db.paymentSchedules,
            data['paymentSchedules']!.map(
              (r) => PaymentScheduleEntry.fromJson(r),
            ),
          );
        }
        if (package.manifest.schemaVersion >= 10 &&
            data.containsKey('paymentScheduleItems')) {
          batch.insertAll(
            _db.paymentScheduleItems,
            data['paymentScheduleItems']!.map(
              (r) => PaymentScheduleItemEntry.fromJson(r),
            ),
          );
        }
        if (package.manifest.schemaVersion >= 10 &&
            data.containsKey('paymentAllocations')) {
          final rows = data['paymentAllocations']!;
          batch.insertAll(
            _db.paymentAllocations,
            rows
                .where((r) => r['reversesAllocationId'] == null)
                .map((r) => PaymentAllocationEntry.fromJson(r)),
          );
          batch.insertAll(
            _db.paymentAllocations,
            rows
                .where((r) => r['reversesAllocationId'] != null)
                .map((r) => PaymentAllocationEntry.fromJson(r)),
          );
        }

        // Returns
        if (data.containsKey('returns')) {
          final rows = data['returns']!.map((r) => ReturnEntry.fromJson(r));
          batch.insertAll(_db.returns, rows);
        }
        batch.insertAll(_db.returnItems, returnLines);
        batch.insertAll(_db.invoiceRevisions, invoiceRevisions);

        // Policies & Audit
        batch.insertAll(_db.policyLimits, access.policyLimits);
        if (data.containsKey('approvalRequests')) {
          final rows = data['approvalRequests']!.map(
            (r) => ApprovalRequest.fromJson(
              package.manifest.schemaVersion < 36
                  ? {
                      ...r,
                      'transactionId': null,
                      'revisionNumber': 1,
                      'payloadHash': null,
                      'policyVersion': null,
                      'expiresAt': null,
                      'reviewerDeviceId': null,
                      'emergencyOverride': false,
                      'consumedAt': null,
                      'consumedTransactionId': null,
                    }
                  : r,
            ),
          );
          batch.insertAll(_db.approvalRequests, rows);
        }
        if (data.containsKey('auditLogs')) {
          final rows = data['auditLogs']!.map((r) => AuditLog.fromJson(r));
          batch.insertAll(_db.auditLogs, rows);
        }
      });
      if (package.manifest.schemaVersion < 8) {
        await _db.inferLegacyPartyBranches();
      }
      if (legacyCatalog) {
        await _db.inferLegacyCatalogBranches();
      }
      if (package.manifest.schemaVersion >= 11) await _validatePaymentCheques();
      if (package.manifest.schemaVersion >= 10) {
        await _validatePaymentAllocations();
      }
      if (package.manifest.hasRestorableSchema &&
          (await _db.customSelect('PRAGMA foreign_key_check').get()).isNotEmpty) {
        throw StateError(
          l10n(
            'تعذّر التحقق من العلاقات بين سجلات النسخة.',
            'Could not verify relationships between backup records.',
          ),
        );
      }
      if (package.manifest.schemaVersion >= 6) {
        final invalid = await _db.customSelect('''
          SELECT 1 FROM stock_counts c
          WHERE c.status NOT IN ('counting', 'review', 'posted', 'cancelled')
             OR EXISTS (
               SELECT 1 FROM stock_count_items i
               WHERE i.count_id = c.id AND c.status IN ('counting', 'review')
                 AND NOT EXISTS (SELECT 1 FROM stock_count_locks l
                   WHERE l.count_id = c.id AND l.product_id = i.product_id
                     AND l.merchant_id = c.merchant_id AND l.branch_id = c.branch_id))
          UNION ALL
          SELECT 1 FROM stock_count_locks l
          LEFT JOIN stock_counts c ON c.id = l.count_id
          LEFT JOIN stock_count_items i ON i.count_id = l.count_id AND i.product_id = l.product_id
          WHERE c.id IS NULL OR i.count_id IS NULL OR c.status NOT IN ('counting', 'review')
             OR l.merchant_id != c.merchant_id OR l.branch_id != c.branch_id
          LIMIT 1
        ''').get();
        if (invalid.isNotEmpty) throw StateError('Invalid stock count locks.');
      }
      if (needsCloudReconciliation) {
        final now = DateTime.now().toUtc();
        await _db
            .into(_db.syncMeta)
            .insertOnConflictUpdate(
              SyncMetaCompanion.insert(
                key: restoreReconciliationRequiredKey,
                value: 'true',
                updatedAt: now,
              ),
            );
        await _db
            .into(_db.syncMeta)
            .insertOnConflictUpdate(
              SyncMetaCompanion.insert(
                key: restoreBackupWatermarkKey,
                value: jsonEncode({
                  'merchant_id': package.manifest.merchantId,
                  'branch_id': package.manifest.branchId,
                  'device_id': package.manifest.deviceId,
                  'writer_epoch': package.manifest.writerEpoch,
                  'last_sequence': package.manifest.lastDeviceSequence ?? 0,
                  'created_at': package.manifest.createdAt.toUtc().toIso8601String(),
                }),
                updatedAt: now,
              ),
            );
      }
      if (session != null || access.accessStatePreserved) {
        await _db.into(_db.auditLogs).insert(
              AuditLogsCompanion.insert(
                id: const Uuid().v4(),
                merchantId: package.manifest.merchantId,
                branchId: Value(session?.branchId ?? package.manifest.branchId),
                userId: Value(session?.userId),
                action: 'backup_restored',
                entityType: 'backup',
                entityId: package.manifest.checksum,
                detailsJson: Value(
                  jsonEncode({
                    'accessStatePreserved': access.accessStatePreserved,
                    'backupCreatedAt': package.manifest.createdAt
                        .toUtc()
                        .toIso8601String(),
                  }),
                ),
                createdAt: Value(DateTime.now()),
              ),
            );
      }
      if (session != null && !identical(_currentSession?.call(), session)) {
        throw StateError(
          l10n(
            'تغيّرت جلسة المالك أثناء استعادة النسخة.',
            'The owner session changed while restoring the backup.',
          ),
        );
      }
    });
  }

  Future<void> _validatePaymentCheques() async {
    final invalid = await _db.customSelect('''
      SELECT 1 FROM payment_cheques c
      LEFT JOIN merchants m ON m.id = c.merchant_id AND m.currency = c.currency
      LEFT JOIN branches b ON b.id = c.branch_id AND b.merchant_id = c.merchant_id
      LEFT JOIN money_accounts a ON a.id = c.account_id AND a.merchant_id = c.merchant_id AND a.branch_id = c.branch_id
      LEFT JOIN customers customer ON c.party_type = 'customer' AND customer.id = c.party_id AND customer.merchant_id = c.merchant_id AND customer.branch_id = c.branch_id
      LEFT JOIN suppliers supplier ON c.party_type = 'supplier' AND supplier.id = c.party_id AND supplier.merchant_id = c.merchant_id AND supplier.branch_id = c.branch_id
      LEFT JOIN party_transactions clear ON clear.id = c.clearing_payment_id AND clear.id = c.id
        AND clear.merchant_id = c.merchant_id AND clear.branch_id = c.branch_id AND clear.party_type = c.party_type AND clear.party_id = c.party_id
        AND clear.money_account_id = c.account_id AND clear.amount = c.amount AND clear.reference_id = c.cheque_number
        AND ((c.party_type = 'customer' AND clear.transaction_type = 'payment_collection' AND clear.direction = 'credit')
          OR (c.party_type = 'supplier' AND clear.transaction_type = 'payment_settlement' AND clear.direction = 'debit'))
      LEFT JOIN party_transactions reversal ON reversal.id = c.reversal_payment_id
        AND reversal.merchant_id = c.merchant_id AND reversal.branch_id = c.branch_id AND reversal.party_type = c.party_type AND reversal.party_id = c.party_id
        AND reversal.money_account_id = c.account_id AND reversal.amount = c.amount AND reversal.reference_id = c.id AND reversal.transaction_type = 'cheque_reversal'
        AND ((c.party_type = 'customer' AND reversal.direction = 'debit') OR (c.party_type = 'supplier' AND reversal.direction = 'credit'))
      WHERE m.id IS NULL OR b.id IS NULL OR a.id IS NULL OR (customer.id IS NULL AND supplier.id IS NULL)
        OR c.amount <= 0 OR c.cheque_number = '' OR c.request_hash = ''
        OR NOT ((c.status IN ('pending', 'cancelled') AND (c.status = 'pending' AND c.cancelled_at IS NULL OR c.status = 'cancelled' AND c.cancelled_at IS NOT NULL) AND c.cleared_at IS NULL AND c.reversed_at IS NULL AND c.clearing_payment_id IS NULL AND c.reversal_payment_id IS NULL AND NOT EXISTS (SELECT 1 FROM party_transactions t WHERE t.id = c.id))
          OR (c.status = 'cleared' AND c.cancelled_at IS NULL AND c.cleared_at IS NOT NULL AND c.reversed_at IS NULL AND clear.id IS NOT NULL AND c.reversal_payment_id IS NULL)
          OR (c.status = 'reversed' AND c.cancelled_at IS NULL AND c.cleared_at IS NOT NULL AND c.reversed_at IS NOT NULL AND clear.id IS NOT NULL AND reversal.id IS NOT NULL))
        OR (c.clearing_payment_id IS NOT NULL AND NOT EXISTS (
          SELECT 1 FROM money_account_movements bank
          WHERE bank.merchant_id = c.merchant_id AND bank.branch_id = c.branch_id AND bank.account_id = c.account_id
            AND bank.transaction_id = c.clearing_payment_id AND bank.kind = 'cheque_clearance'
          GROUP BY bank.transaction_id HAVING COUNT(*) = 1 AND MIN(bank.currency) = c.currency
            AND MIN(bank.signed_amount) = CASE WHEN c.party_type = 'customer' THEN c.amount ELSE -c.amount END
        ))
        OR (c.reversal_payment_id IS NOT NULL AND NOT EXISTS (
          SELECT 1 FROM money_account_movements bank
          WHERE bank.merchant_id = c.merchant_id AND bank.branch_id = c.branch_id AND bank.account_id = c.account_id
            AND bank.transaction_id = c.reversal_payment_id AND bank.kind = 'cheque_reversal'
          GROUP BY bank.transaction_id HAVING COUNT(*) = 1 AND MIN(bank.currency) = c.currency
            AND MIN(bank.signed_amount) = CASE WHEN c.party_type = 'customer' THEN -c.amount ELSE c.amount END
        ))
      LIMIT 1
    ''').getSingleOrNull();
    if (invalid != null) throw StateError('Invalid payment cheque data.');
  }
  Future<void> _validatePaymentAllocations() async {
    final invalid = await _db.customSelect('''
      WITH invoices AS (
        SELECT id, merchant_id, branch_id, customer_id AS party_id, 'customer' AS party_type FROM sales
        UNION ALL
        SELECT id, merchant_id, branch_id, supplier_id, 'supplier' FROM purchases
      )
      SELECT 1 FROM payment_schedules s
      LEFT JOIN invoices i ON i.id = s.invoice_id AND i.merchant_id = s.merchant_id AND i.branch_id = s.branch_id
        AND i.party_id = s.party_id AND i.party_type = s.party_type
      LEFT JOIN merchants m ON m.id = s.merchant_id AND m.currency = s.currency
      WHERE i.id IS NULL OR m.id IS NULL OR NOT EXISTS (SELECT 1 FROM payment_schedule_items item WHERE item.schedule_id = s.id)
      UNION ALL
      SELECT 1 FROM payment_schedule_items item LEFT JOIN payment_schedules s ON s.id = item.schedule_id WHERE s.id IS NULL
      UNION ALL
      SELECT 1 FROM payment_allocations a
      LEFT JOIN invoices i ON i.id = a.invoice_id AND i.merchant_id = a.merchant_id AND i.branch_id = a.branch_id
        AND i.party_id = a.party_id AND i.party_type = a.party_type
      LEFT JOIN merchants m ON m.id = a.merchant_id AND m.currency = a.currency
      LEFT JOIN party_transactions t ON t.id = a.payment_id AND t.merchant_id = a.merchant_id AND t.branch_id = a.branch_id
        AND t.party_id = a.party_id AND t.party_type = a.party_type AND t.payment_request_hash IS NOT NULL
        AND ((a.party_type = 'customer' AND t.transaction_type = 'payment_collection' AND t.direction = 'credit')
          OR (a.party_type = 'supplier' AND t.transaction_type = 'payment_settlement' AND t.direction = 'debit'))
      LEFT JOIN payment_schedule_items item ON item.id = a.installment_id
      LEFT JOIN payment_schedules s ON s.id = item.schedule_id AND s.invoice_id = a.invoice_id
        AND s.merchant_id = a.merchant_id AND s.branch_id = a.branch_id AND s.party_id = a.party_id
        AND s.party_type = a.party_type AND s.currency = a.currency
      LEFT JOIN payment_allocations prior ON prior.id = a.reverses_allocation_id AND prior.payment_id = a.payment_id
        AND prior.invoice_id = a.invoice_id AND prior.merchant_id = a.merchant_id AND prior.branch_id = a.branch_id
        AND prior.party_type = a.party_type AND prior.party_id = a.party_id AND prior.currency = a.currency
        AND prior.installment_id IS a.installment_id AND prior.signed_amount > 0 AND prior.signed_amount = -a.signed_amount
      WHERE i.id IS NULL OR m.id IS NULL OR t.id IS NULL OR (a.installment_id IS NOT NULL AND s.id IS NULL)
        OR (a.signed_amount < 0 AND prior.id IS NULL) OR (a.signed_amount > 0 AND a.reverses_allocation_id IS NOT NULL)
      UNION ALL
      SELECT 1 FROM payment_allocations a JOIN party_transactions t ON t.id = a.payment_id
      WHERE a.signed_amount > 0 AND NOT EXISTS (SELECT 1 FROM payment_allocations release WHERE release.reverses_allocation_id = a.id)
      GROUP BY a.payment_id HAVING SUM(a.signed_amount) > MAX(t.amount)
      LIMIT 1
    ''').getSingleOrNull();
    if (invalid != null) {
      throw StateError(
        l10n(
          'سجلات تخصيص الدفعات في النسخة الاحتياطية غير متطابقة',
          'Payment allocation records in the backup are inconsistent',
        ),
      );
    }
  }
}
