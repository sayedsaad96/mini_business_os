import 'package:drift/drift.dart';

import '../quantity/quantity.dart';
import '../quantity/stock_valuation.dart';
import 'app_database.dart';

class StockValueChange {
  const StockValueChange({
    required this.quantityRaw,
    required this.inventoryValue,
    required this.valueDelta,
    required this.needsReview,
  });

  final BigInt quantityRaw;
  final BigInt? inventoryValue;
  final BigInt? valueDelta;
  final bool needsReview;

  int? averageCost(int scale) {
    final value = inventoryValue;
    if (value == null) return null;
    return StockValuation.unitCostMinor(value, quantityRaw, scale);
  }
}

/// Quantity at a branch/product position, expressed in its base unit scale.
class StockQuantity {
  const StockQuantity._(this.product, this.level, this.onHand);

  final ProductEntry product;
  final StockLevelEntry? level;
  final Quantity onHand;

  /// Load this position inside the transaction that will change it.
  static Future<StockQuantity> load(
    AppDatabase db, {
    required String merchantId,
    required String branchId,
    required String productId,
  }) async {
    final stock = await read(
      db,
      merchantId: merchantId,
      branchId: branchId,
      productId: productId,
    );
    await requireUnfrozen(
      db,
      merchantId: merchantId,
      branchId: branchId,
      productId: productId,
      productName: stock.product.name,
    );
    return stock;
  }

  static Future<void> requireUnfrozen(
    AppDatabase db, {
    required String merchantId,
    required String productId,
    String? branchId,
    required String productName,
  }) async {
    final query = db.select(db.stockCountLocks)
      ..where(
        (lock) =>
            lock.merchantId.equals(merchantId) &
            lock.productId.equals(productId),
      )
      ..limit(1);
    if (branchId != null) query.where((lock) => lock.branchId.equals(branchId));
    if (await query.getSingleOrNull() != null) {
      throw StateError('الصنف $productName مجمّد حتى ترحيل الجرد أو إلغائه');
    }
  }

  /// Read the balance for a count snapshot without acquiring permission to write.
  static Future<StockQuantity> read(
    AppDatabase db, {
    required String merchantId,
    required String branchId,
    required String productId,
  }) async {
    final product =
        await (db.select(db.products)..where(
              (p) => p.id.equals(productId) & p.merchantId.equals(merchantId),
            ))
            .getSingleOrNull();
    if (product == null) throw StateError('الصنف غير موجود في النشاط');

    final level =
        await (db.select(db.stockLevels)..where(
              (s) =>
                  s.merchantId.equals(merchantId) &
                  s.branchId.equals(branchId) &
                  s.productId.equals(productId),
            ))
            .getSingleOrNull();
    final unit =
        await (db.select(db.units)..where(
              (u) =>
                  u.id.equals(product.baseUnitId) &
                  u.merchantId.equals(merchantId),
            ))
            .getSingleOrNull();

    // Older records may only have a known scale in the existing stock level.
    final scale = unit?.scale ?? level?.quantityScale;
    if (scale == null ||
        scale <= 0 ||
        (level != null && level.quantityScale <= 0)) {
      throw StateError('مقياس وحدة المخزون غير متاح للصنف ${product.name}');
    }
    final onHand = level == null
        ? Quantity.zero(scale: scale)
        : Quantity(
            level.currentQuantityValue.toInt(),
            scale: level.quantityScale,
          ).rescaleExact(scale);
    return StockQuantity._(product, level, onHand);
  }

  Quantity normalize(Quantity quantity, {int multiplier = 1}) =>
      quantity.rescaleExact(onHand.scale, multiplier: multiplier);

  BigInt? get carryingValue =>
      level?.inventoryValue ?? (onHand.isZero ? BigInt.zero : null);

  StockValueChange issue(Quantity quantity) {
    if (!quantity.isPositive || quantity.scale != onHand.scale) {
      throw ArgumentError('Stock issue must use a positive base quantity');
    }
    final onHandRaw = BigInt.from(onHand.rawValue);
    final issuedRaw = BigInt.from(quantity.rawValue);
    if (issuedRaw > onHandRaw) {
      throw StateError('الكمية المتاحة غير كافية للصنف ${product.name}');
    }
    final value = carryingValue;
    final allocated = value == null
        ? null
        : StockValuation.applyIssue(
            onHandRaw: onHandRaw,
            carryingValue: value,
            issuedRaw: issuedRaw,
          ).issueCost;
    return valueChange(
      -quantity,
      valueDelta: allocated == null ? null : -allocated,
    );
  }

  StockValueChange valueChange(Quantity delta, {required BigInt? valueDelta}) {
    final nextQuantity = apply(delta);
    final originalValue = carryingValue;
    if (valueDelta != null) StockValuation.checkedInt64(valueDelta);
    final nextValue = originalValue == null || valueDelta == null
        ? (nextQuantity == BigInt.zero ? BigInt.zero : null)
        : StockValuation.checkedInt64(originalValue + valueDelta);
    if (nextValue != null &&
        (nextValue.isNegative ||
            (nextQuantity == BigInt.zero && nextValue != BigInt.zero))) {
      throw StateError(
        'قيمة حركة المخزون لا تتوافق مع الرصيد المتبقي للصنف ${product.name}',
      );
    }
    return StockValueChange(
      quantityRaw: nextQuantity,
      inventoryValue: nextValue,
      valueDelta: valueDelta,
      needsReview:
          (level?.needsValuationReview ?? false) ||
          originalValue == null ||
          valueDelta == null,
    );
  }

  BigInt apply(Quantity delta) {
    if (delta.scale != onHand.scale) {
      throw ArgumentError('Stock delta must use the base scale');
    }
    final next = BigInt.from(onHand.rawValue) + BigInt.from(delta.rawValue);
    if (delta.isNegative && next.isNegative) {
      throw StateError('الكمية المتاحة غير كافية للصنف ${product.name}');
    }
    if (next > (BigInt.one << 63) - BigInt.one) {
      throw RangeError('Stock quantity exceeds the signed integer range');
    }
    return next;
  }
}
