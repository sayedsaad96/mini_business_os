import 'package:drift/drift.dart';

import '../l10n/app_locale_state.dart';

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
  const StockQuantity._(this.product, this.unit, this.level, this.onHand);

  final ProductEntry product;
  final UnitEntry unit;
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
      throw StateError(
        l10n(
          'الصنف $productName مجمّد حتى ترحيل الجرد أو إلغائه',
          'Item $productName is frozen until the stock count is posted or cancelled',
        ),
      );
    }
  }

  /// Read the balance for a count snapshot without acquiring permission to write.
  static Future<StockQuantity> read(
    AppDatabase db, {
    required String merchantId,
    required String branchId,
    required String productId,
  }) async {
    final product = await requireProduct(
      db,
      merchantId: merchantId,
      branchId: branchId,
      productId: productId,
    );
    final unit = await requireUnit(
      db,
      merchantId: merchantId,
      branchId: branchId,
      unitId: product.baseUnitId,
    );

    final level =
        await (db.select(db.stockLevels)..where(
              (s) =>
                  s.merchantId.equals(merchantId) &
                  s.branchId.equals(branchId) &
                  s.productId.equals(productId),
            ))
            .getSingleOrNull();
    final scale = unit.scale;
    if (level != null && level.quantityScale <= 0) {
      throw StateError(
        l10n(
          'مقياس وحدة المخزون غير متاح للصنف ${product.name}',
          'Inventory unit scale is unavailable for item ${product.name}',
        ),
      );
    }
    final onHand = level == null
        ? Quantity.zero(scale: scale)
        : Quantity(
            level.currentQuantityValue.toInt(),
            scale: level.quantityScale,
          ).rescaleExact(scale);
    return StockQuantity._(product, unit, level, onHand);
  }

  static Future<ProductEntry> requireProduct(
    AppDatabase db, {
    required String merchantId,
    required String branchId,
    required String productId,
  }) async =>
      await (db.select(db.products)..where(
            (product) =>
                product.id.equals(productId) &
                product.merchantId.equals(merchantId) &
                product.branchId.equals(branchId),
          ))
          .getSingleOrNull() ??
      (throw StateError(
        l10n(
          'الصنف خارج كتالوج هذا الفرع أو يحتاج مراجعة',
          'Item is outside this branch catalog or requires review',
        ),
      ));

  static Future<UnitEntry> requireUnit(
    AppDatabase db, {
    required String merchantId,
    required String branchId,
    required String unitId,
  }) async =>
      await (db.select(db.units)..where(
            (unit) =>
                unit.id.equals(unitId) &
                unit.merchantId.equals(merchantId) &
                unit.branchId.equals(branchId) &
                unit.scale.isBiggerThanValue(0),
          ))
          .getSingleOrNull() ??
      (throw StateError(
        l10n(
          'وحدة القياس خارج كتالوج هذا الفرع أو غير صالحة',
          'Unit of measure is outside this branch catalog or invalid',
        ),
      ));

  Quantity normalize(Quantity quantity, {int multiplier = 1}) =>
      quantity.rescaleExact(onHand.scale, multiplier: multiplier);

  Future<void> requireCatalogConversion(
    AppDatabase db,
    String unitId,
    int multiplier,
  ) async {
    if (unitId == unit.id && multiplier == 1) return;
    if (multiplier > 0) {
      final packages = db.productUnits;
      final units = db.units;
      final match =
          await (db.select(packages).join([
                  innerJoin(
                    units,
                    units.id.equalsExp(packages.unitId) &
                        units.merchantId.equals(product.merchantId) &
                        units.branchId.equals(product.branchId!) &
                        units.scale.isBiggerThanValue(0),
                  ),
                ])
                ..where(
                  packages.productId.equals(product.id) &
                      packages.unitId.equals(unitId) &
                      packages.conversionFactor.equals(multiplier),
                )
                ..limit(1))
              .getSingleOrNull();
      if (match != null) return;
    }
    throw StateError(
      l10n(
        'وحدة البيع أو الشراء ومعاملها خارج تعريف الصنف في هذا الفرع',
        'Sale/purchase unit and factor are outside the item definition in this branch',
      ),
    );
  }

  BigInt? get carryingValue =>
      level?.inventoryValue ?? (onHand.isZero ? BigInt.zero : null);

  StockValueChange issue(Quantity quantity) {
    if (!quantity.isPositive || quantity.scale != onHand.scale) {
      throw ArgumentError('Stock issue must use a positive base quantity');
    }
    final onHandRaw = BigInt.from(onHand.rawValue);
    final issuedRaw = BigInt.from(quantity.rawValue);
    if (issuedRaw > onHandRaw) {
      throw StateError(
        l10n(
          'الكمية المتاحة غير كافية للصنف ${product.name}',
          'Insufficient available quantity for item ${product.name}',
        ),
      );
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
        l10n(
          'قيمة حركة المخزون لا تتوافق مع الرصيد المتبقي للصنف ${product.name}',
          'Stock movement value does not match the remaining balance for item ${product.name}',
        ),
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
      throw StateError(
        l10n(
          'الكمية المتاحة غير كافية للصنف ${product.name}',
          'Insufficient available quantity for item ${product.name}',
        ),
      );
    }
    if (next > (BigInt.one << 63) - BigInt.one) {
      throw RangeError('Stock quantity exceeds the signed integer range');
    }
    return next;
  }
}
