import 'package:drift/drift.dart';
import 'package:uuid/uuid.dart';

import '../../../../core/database/app_database.dart';
import '../../../../core/database/stock_quantity.dart';
import '../../../../core/database/warehouse_issue.dart';
import '../../../../core/l10n/app_locale_state.dart';
import '../../../../core/money/currency.dart';
import '../../../../core/money/money.dart';
import '../../../../core/posting/canonical_json.dart';
import '../../../../core/posting/posting_context.dart';
import '../../../../core/posting/posting_gateway.dart';
import '../../../../core/quantity/quantity.dart';
import '../../../../core/quantity/stock_valuation.dart';
import '../../../activation/domain/models/business_preset.dart';
import '../../../auth/domain/models/app_capability.dart';
import '../../../auth/domain/services/staff_access_authorizer.dart';
import '../../domain/models/stock_movement.dart';
import '../../domain/repositories/production_repository.dart';

typedef _Line = ({
  StockQuantity stock,
  Quantity delta,
  StockValueChange change,
});
typedef _Plan = ({ProductionQuote quote, List<_Line> lines});

class ProductionRepositoryImpl implements ProductionRepository {
  ProductionRepositoryImpl(this._db, this._access, this._gateway);

  final AppDatabase _db;
  final StaffAccessAuthorizer _access;
  final PostingGateway _gateway;
  static const _uuid = Uuid();

  @override
  Future<ProductionQuote> preview(ProductionOrder order) =>
      _db.transaction(() async {
        final session = await _access.requireCapability(
          AppCapability.manageInventory,
          merchantId: order.merchantId,
          branchId: order.branchId,
        );
        return (await _plan(order, session.id)).quote;
      });

  @override
  Future<void> complete(ProductionOrder order, ProductionQuote quote) async {
    await _gateway.post(
      PostingRequest(
        transactionId: order.id,
        merchantId: order.merchantId,
        branchId: order.branchId,
        sessionId: quote.sessionId,
        action: stockMovementAction,
        payloadHash: contentHash([_terms(order), quote.revision]),
      ),
      (context) async {
        final plan = await _plan(order, context.sessionId);
        if (plan.quote.revision != quote.revision ||
            plan.quote.totalCost != quote.totalCost ||
            plan.quote.unitCost != quote.unitCost) {
          throw StateError(
            l10n(
              'تغيّر المخزون أو الأمر. راجع التكلفة مجددًا.',
              'Stock or order changed. Review the cost again.',
            ),
          );
        }

        final now = DateTime.now().toUtc();
        final movements = <StockMovementEntry>[];
        final levels = <StockLevelEntry>[];
        for (final line in plan.lines) {
          final stock = line.stock;
          final change = line.change;
          final delta = line.delta;
          final output = delta.isPositive;
          final warehouseId = output
              ? null
              : await issueWarehouseStock(_db, stock, change.quantityRaw);
          final type = output
              ? StockMovementType.productionReceipt
              : StockMovementType.productionIssue;
          final unitCost = StockValuation.unitCostMinor(
            change.valueDelta!.abs(),
            BigInt.from(delta.rawValue.abs()),
            delta.scale,
          );
          levels.add(
            StockLevelEntry(
              id: stock.level?.id ?? _uuid.v4(),
              merchantId: context.merchantId,
              branchId: context.branchId,
              productId: stock.product.id,
              currentQuantityValue: change.quantityRaw,
              quantityScale: delta.scale,
              inventoryValue: change.inventoryValue,
              needsValuationReview: change.needsReview,
              averageCost: change.averageCost(delta.scale)!,
              lastCost: output ? unitCost : stock.level!.lastCost,
              updatedAt: now,
            ),
          );
          movements.add(
            StockMovementEntry(
              id: _uuid.v4(),
              merchantId: context.merchantId,
              branchId: context.branchId,
              productId: stock.product.id,
              movementType: type.toDbString(),
              quantityValue: BigInt.from(delta.rawValue),
              quantityScale: delta.scale,
              inventoryValueDelta: change.valueDelta,
              costPrice: unitCost,
              referenceType: 'production_order',
              warehouseId: warehouseId,
              referenceId: order.id,
              createdAt: now,
              createdByUserId: context.actorId,
            ),
          );
        }
        await _db.batch((batch) {
          batch.insertAllOnConflictUpdate(_db.stockLevels, levels);
          batch.insertAll(_db.stockMovements, movements);
        });
        return PostingCommit(
          effectiveAt: now,
          effects: {
            'production_order': {
              ..._terms(order),
              'currency': quote.totalCost.currency.code,
              'materials_value': plan.lines.last.change.valueDelta!.toString(),
            },
            'stock_movements': [for (final row in movements) row.toJson()],
            'stock_levels': [for (final row in levels) row.toJson()],
          },
        );
      },
    );
  }

  Map<String, Object?> _terms(ProductionOrder order) => {
    'id': order.id,
    'merchant_id': order.merchantId,
    'branch_id': order.branchId,
    'output': order.outputProductId,
    'quantity': order.outputQuantity.rawValue.toString(),
    'scale': order.outputQuantity.scale,
    'materials': {
      for (final e in order.materials.entries)
        e.key: [e.value.rawValue.toString(), e.value.scale],
    },
  };

  Future<_Plan> _plan(ProductionOrder order, String sessionId) async {
    if (order.id.trim().isEmpty ||
        order.materials.isEmpty ||
        order.materials.containsKey(order.outputProductId)) {
      throw StateError(
        l10n(
          'اختر منتجًا تامًا وخامات مختلفة عنه.',
          'Choose a finished product and distinct materials.',
        ),
      );
    }
    final merchant = await (_db.select(
      _db.merchants,
    )..where((m) => m.id.equals(order.merchantId))).getSingle();
    final settings = await (_db.select(
      _db.merchantSettings,
    )..where((s) => s.merchantId.equals(order.merchantId))).getSingleOrNull();
    final enabled =
        merchant.businessPreset == BusinessPreset.factoryOperations.code ||
        (settings?.manufacturingEnabled ?? false);
    if (!enabled) {
      throw StateError(
        l10n(
          'أوامر الإنتاج متاحة فقط عند تفعيل التصنيع من الإعدادات أو نشاط المصنع.',
          'Production orders require manufacturing to be enabled in settings or a factory profile.',
        ),
      );
    }
    final currency = Currency.fromCode(merchant.currency);
    final products = [...order.materials.keys, order.outputProductId];
    // Roll-tracked products also need a physical cut or roll allocation.
    final rolls =
        await (_db.select(_db.commercialRecords)
              ..where(
                (r) =>
                    r.merchantId.equals(order.merchantId) &
                    r.branchId.equals(order.branchId) &
                    r.kind.equals('fabric_profiles') &
                    r.id.isIn(products),
              )
              ..limit(1))
            .getSingleOrNull();
    if (rolls != null) {
      throw StateError(
        l10n(
          'لا يمكن استخدام صنف مرتبط بلفات في أمر الإنتاج.',
          'Roll-tracked products require a roll allocation.',
        ),
      );
    }
    final lines = <_Line>[];
    var total = BigInt.zero;
    for (final material in order.materials.entries) {
      final stock = await _load(order, material.key, material.value);
      final change = stock.issue(material.value);
      total = StockValuation.checkedInt64(total - change.valueDelta!);
      lines.add((stock: stock, delta: -material.value, change: change));
    }
    final quantity = order.outputQuantity;
    final output = await _load(order, order.outputProductId, quantity);
    // Transfer the entire carrying value. Rounding unit cost before multiplying
    // by the output quantity would create or destroy value.
    lines.add((
      stock: output,
      delta: quantity,
      change: output.valueChange(quantity, valueDelta: total),
    ));
    final revision = contentHash([
      _terms(order),
      currency.code,
      for (final line in lines)
        [
          line.stock.product.id,
          line.stock.product.name,
          line.stock.unit.id,
          line.stock.onHand.rawValue,
          line.stock.carryingValue,
        ],
    ]);
    final quote = ProductionQuote(
      totalCost: Money(StockValuation.toMinorUnits(total), currency: currency),
      unitCost: Money(
        StockValuation.unitCostMinor(
          total,
          BigInt.from(quantity.rawValue),
          quantity.scale,
        ),
        currency: currency,
      ),
      revision: revision,
      sessionId: sessionId,
    );
    return (quote: quote, lines: lines);
  }

  Future<StockQuantity> _load(
    ProductionOrder order,
    String product,
    Quantity quantity,
  ) async {
    final stock = await StockQuantity.load(
      _db,
      merchantId: order.merchantId,
      branchId: order.branchId,
      productId: product,
    );
    if (!stock.product.trackStock ||
        !stock.product.isActive ||
        stock.onHand.isNegative ||
        stock.carryingValue == null ||
        stock.level?.needsValuationReview == true) {
      throw StateError(
        l10n(
          'راجع رصيد وتكلفة الصنف ${stock.product.name} قبل الإنتاج.',
          'Review stock and valuation for ${stock.product.name} before production.',
        ),
      );
    }
    if (!quantity.isPositive || quantity.scale != stock.unit.scale) {
      throw StateError(
        l10n(
          'أدخل كمية موجبة بوحدة الصنف ${stock.product.name}.',
          'Enter a positive base quantity for ${stock.product.name}.',
        ),
      );
    }
    return stock;
  }
}
