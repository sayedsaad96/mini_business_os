import '../../../../core/database/app_database.dart';
import '../../domain/models/backup_package.dart';
import 'backup_value_serializer.dart';

class BackupDeserializer {
  final AppDatabase _db;

  BackupDeserializer(this._db);

  /// Atomically restores all database tables from the provided BackupPackage
  Future<void> restore(
    BackupPackage package, {
    bool forceMerchantOverride = false,
  }) async {
    // 1. Verify Checksum integrity before touching database
    if (!package.verifyChecksum()) {
      throw StateError(
          'فشل التحقق من سلامة النسخة الاحتياطية: البصمة الرقمية (Checksum) غير متطابقة.');
    }

    final data = package.data;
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
    const stockSerializer = BackupValueSerializer();
    final legacyCatalog = package.manifest.schemaVersion < 9;

    // 2. Execute within an atomic transaction
    await _db.transaction(() async {
      // Step A: Clear all tables in child-to-parent order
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
      await _db.delete(_db.users).go();
      await _db.delete(_db.devices).go();
      await _db.delete(_db.branches).go();
      await _db.delete(_db.merchants).go();

      // Step B: Insert all tables in parent-to-child order using batch
      await _db.batch((batch) {
        // Tenants
        if (data.containsKey('merchants')) {
          final rows = data['merchants']!.map((r) => Merchant.fromJson(r));
          batch.insertAll(_db.merchants, rows);
        }
        if (data.containsKey('branches')) {
          final rows = data['branches']!.map((r) => Branch.fromJson(r));
          batch.insertAll(_db.branches, rows);
        }
        if (data.containsKey('devices')) {
          final rows = data['devices']!.map((r) => Device.fromJson(r));
          batch.insertAll(_db.devices, rows);
        }
        if (data.containsKey('users')) {
          final rows = data['users']!.map((r) => User.fromJson(r));
          batch.insertAll(_db.users, rows);
        }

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
          final rows = data['products']!.map((r) => ProductEntry.fromJson(
            legacyCatalog ? {...r, 'branchId': null} : r,
          ));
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
          final rows =
              data['stockMovements']!.map((r) => StockMovementEntry.fromJson(r, serializer: stockSerializer));
          batch.insertAll(_db.stockMovements, rows);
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
          final rows = data['saleItems']!.map((r) => SaleItemEntry.fromJson(r, serializer: stockSerializer));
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
          final rows =
              data['purchaseItems']!.map((r) => PurchaseItemEntry.fromJson(r));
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
          final rows = data['partyTransactions']!
              .map((r) => PartyTransactionEntry.fromJson(r));
          batch.insertAll(_db.partyTransactions, rows);
        }

        // Returns
        if (data.containsKey('returns')) {
          final rows = data['returns']!.map((r) => ReturnEntry.fromJson(r));
          batch.insertAll(_db.returns, rows);
        }
        if (data.containsKey('returnItems')) {
          final rows =
              data['returnItems']!.map((r) => ReturnItemEntry.fromJson(r, serializer: stockSerializer));
          batch.insertAll(_db.returnItems, rows);
        }

        // Policies & Audit
        if (data.containsKey('policyLimits')) {
          final rows =
              data['policyLimits']!.map((r) => PolicyLimitRow.fromJson(r));
          batch.insertAll(_db.policyLimits, rows);
        }
        if (data.containsKey('approvalRequests')) {
          final rows = data['approvalRequests']!
              .map((r) => ApprovalRequest.fromJson(r));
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
    });
  }
}
