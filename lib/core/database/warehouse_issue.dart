import 'package:drift/drift.dart';

import '../l10n/app_locale_state.dart';
import 'app_database.dart';
import 'stock_quantity.dart';

/// Debit the allocated part of a branch issue, in the same transaction.
/// Receipts without a warehouse remain unallocated. A named issue can use
/// that remainder, but cannot take stock assigned to a different warehouse.
Future<String?> issueWarehouseStock(
  AppDatabase db,
  StockQuantity stock,
  BigInt branchRemaining, {
  String? warehouseId,
}) async {
  final levels = db.warehouseStockLevels;
  final warehouses = db.warehouses;
  final product = stock.product;
  final rows =
      await (db.select(levels).join([
            innerJoin(
              warehouses,
              warehouses.id.equalsExp(levels.warehouseId) &
                  warehouses.branchId.equalsExp(levels.branchId) &
                  warehouses.merchantId.equalsExp(levels.merchantId),
            ),
          ])..where(
            levels.merchantId.equals(product.merchantId) &
                levels.branchId.equals(product.branchId!) &
                levels.productId.equals(product.id),
          ))
          .get();
  if (warehouseId != null) {
    final selected =
        await (db.select(warehouses)..where(
              (w) =>
                  w.id.equals(warehouseId) &
                  w.merchantId.equals(product.merchantId) &
                  w.branchId.equals(product.branchId!) &
                  w.isActive.equals(true),
            ))
            .getSingleOrNull();
    if (selected == null) {
      throw StateError(
        l10n(
          'المخزن غير متاح في هذا الفرع',
          'Warehouse unavailable in this branch',
        ),
      );
    }
  }
  var allocated = BigInt.zero;
  final candidates = <WarehouseStockLevelEntry>[];
  WarehouseStockLevelEntry? preferred;
  for (final row in rows) {
    final level = row.readTable(levels);
    final warehouse = row.readTable(warehouses);
    if (level.quantityScale != stock.unit.scale) {
      throw StateError(
        l10n('راجع وحدة رصيد المخزن', 'Check the warehouse stock unit'),
      );
    }
    if (level.currentQuantityValue <= BigInt.zero) continue;
    allocated += level.currentQuantityValue;
    if (!warehouse.isActive) continue;
    if (warehouseId != null && warehouse.id != warehouseId) continue;
    candidates.add(level);
    if (warehouse.isDefault) preferred = level;
  }
  if (allocated > BigInt.from(stock.onHand.rawValue)) {
    throw StateError(
      l10n(
        'مجموع أرصدة المخازن أكبر من رصيد الفرع. راجع الأرصدة قبل الصرف',
        'Warehouse balances exceed branch stock. Review balances before issuing.',
      ),
    );
  }
  final requiredDebit = allocated - branchRemaining;
  if (warehouseId == null && requiredDebit <= BigInt.zero) return null;
  final source =
      preferred ?? (candidates.length == 1 ? candidates.single : null);
  final available = source?.currentQuantityValue ?? BigInt.zero;
  if (available < requiredDebit) {
    throw StateError(
      l10n(
        'رصيد المخزن لا يكفي. حوّل الكمية المطلوبة من المخزن الآخر أولًا',
        'Insufficient warehouse stock. Transfer the required quantity first.',
      ),
    );
  }
  if (source == null) return warehouseId;
  final issue = BigInt.from(stock.onHand.rawValue) - branchRemaining;
  final debit = warehouseId == null
      ? requiredDebit
      : (issue < available ? issue : available);
  await (db.update(levels)..where((s) => s.id.equals(source.id))).write(
    WarehouseStockLevelsCompanion(
      currentQuantityValue: Value(available - debit),
      updatedAt: Value(DateTime.now().toUtc()),
    ),
  );
  return source.warehouseId;
}
