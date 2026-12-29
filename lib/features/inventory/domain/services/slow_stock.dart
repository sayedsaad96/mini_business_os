import 'dart:math' as math;

import 'package:drift/drift.dart';
import 'package:uuid/uuid.dart';

import '../../../../core/quantity/quantity.dart';
import '../../../../core/quantity/stock_valuation.dart';
import '../../../../core/time/business_time_zone.dart';
import '../../../auth/domain/models/app_capability.dart';
import '../../../commercial/domain/feature_access.dart';
import '../../../commercial/domain/linked_sales.dart';
import '../../../products/domain/services/replacement_pricing.dart';

const int _scale = 1000000;
int _base(int raw, int scale, int multiplier) => Quantity(
  raw,
  scale: scale,
).rescaleExact(_scale, multiplier: multiplier).rawValue;

class SlowItem {
  const SlowItem({
    required this.productId,
    required this.name,
    required this.baseQuantity,
    required this.exposureMinor,
    required this.estimated,
    required this.days,
    required this.lastSale,
    required this.firstSupply,
    required this.lastSupply,
    required this.seasonal,
    required this.sellingPriceMinor,
    required this.minSellingPriceMinor,
  });

  final String productId, name;
  final int baseQuantity;
  final int? exposureMinor, days, minSellingPriceMinor;
  final int sellingPriceMinor;
  final DateTime? lastSale, firstSupply, lastSupply;
  final bool estimated, seasonal;
  bool get isSlow => !seasonal && days != null && days! >= 60;
  String? get bucket => !isSlow
      ? null
      : days! >= 180
      ? '180+'
      : days! >= 90
      ? '90-179'
      : '60-89';
}

class DiscountSimulation {
  const DiscountSimulation({
    required this.grossMinor,
    required this.netMinor,
    required this.floorMinor,
    required this.replacementMinor,
  });
  final int grossMinor, netMinor;
  final int? floorMinor, replacementMinor;
  bool get violatesFloor => floorMinor != null && grossMinor < floorMinor!;
  int? get replacementGapMinor =>
      replacementMinor == null ? null : netMinor - replacementMinor!;
}

/// Read-only inventory analysis and explicit, local-only owner decisions.
class SlowStockService {
  const SlowStockService(this.scope);
  final CommercialScope scope;
  static const _uuid = Uuid();

  Future<void> _view() async {
    await scope.require(ValueFeature.slowStock, AppCapability.viewInventory);
    await scope.require(
      ValueFeature.slowStock,
      AppCapability.viewProfitReports,
    );
  }

  Future<void> _manage() async {
    await _view();
    await scope.require(ValueFeature.slowStock, AppCapability.manageInventory);
  }

  Future<List<SlowItem>> rank({DateTime? asOf}) async {
    await _view();
    return scope.db.transaction(() => _rank((asOf ?? DateTime.now()).toUtc()));
  }

  Future<List<SlowItem>> _rank(DateTime now) async {
    final db = scope.db;
    final m = scope.merchantId, b = scope.branchId;
    final branch = await (db.select(
      db.branches,
    )..where((r) => r.id.equals(b) & r.merchantId.equals(m))).getSingleOrNull();
    final zone = branch?.businessTimeZone ?? BusinessTimeZone.defaultId;
    final today = BusinessTimeZone.dateAt(now, zone);
    final products =
        await (db.select(db.products)..where(
              (p) =>
                  p.merchantId.equals(m) &
                  (p.branchId.equals(b) | p.branchId.isNull()) &
                  p.isActive.equals(true) &
                  p.trackStock.equals(true),
            ))
            .get();
    final levels = await (db.select(
      db.stockLevels,
    )..where((s) => s.merchantId.equals(m) & s.branchId.equals(b))).get();
    final stockByProduct = {for (final l in levels) l.productId: l};
    if (stockByProduct.length != levels.length) {
      throw StateError('Ambiguous inventory');
    }
    final exclusions = {
      for (final e in await scope.rows('stock_exclusions'))
        e['id'] as String: e,
    };
    final stamp = now.millisecondsSinceEpoch ~/ 1000;
    final sales = await db
        .customSelect(
          '''
      SELECT i.id,i.product_id,i.quantity_value,i.quantity_scale,i.base_unit_multiplier,
             s.created_at AS sold_at
      FROM sale_items i JOIN sales s ON s.id=i.sale_id
      WHERE s.merchant_id=? AND s.branch_id=? AND s.status='completed' AND s.created_at<=?
      ORDER BY s.created_at DESC,i.id
    ''',
          variables: [
            Variable.withString(m),
            Variable.withString(b),
            Variable.withInt(stamp),
          ],
        )
        .get();
    final returns = await db
        .customSelect(
          '''
      SELECT i.source_invoice_item_id AS source_id,i.quantity,i.quantity_scale,i.base_unit_multiplier
      FROM return_items i JOIN returns r ON r.id=i.return_id
      WHERE r.merchant_id=? AND r.branch_id=? AND r.return_type='sale_return'
        AND r.created_at<=? AND i.source_invoice_item_id IS NOT NULL
    ''',
          variables: [
            Variable.withString(m),
            Variable.withString(b),
            Variable.withInt(stamp),
          ],
        )
        .get();
    final returned = <String, int>{};
    for (final row in returns) {
      final id = row.read<String>('source_id');
      returned[id] =
          (returned[id] ?? 0) +
          _base(
            row.read<int>('quantity'),
            row.readNullable<int>('quantity_scale') ?? 1000,
            row.read<int>('base_unit_multiplier'),
          );
    }
    final latestSale = <String, DateTime>{};
    for (final row in sales) {
      final id = row.read<String>('id'),
          product = row.read<String>('product_id');
      final quantity = _base(
        row.read<int>('quantity_value'),
        row.read<int>('quantity_scale'),
        row.read<int>('base_unit_multiplier'),
      );
      if (quantity > (returned[id] ?? 0)) {
        latestSale.putIfAbsent(
          product,
          () => DateTime.fromMillisecondsSinceEpoch(
            row.read<int>('sold_at') * 1000,
            isUtc: true,
          ),
        );
      }
    }
    final movements = await db
        .customSelect(
          '''
      SELECT sm.product_id,sm.created_at FROM stock_movements sm
      LEFT JOIN purchases p ON p.id=sm.reference_id AND p.merchant_id=sm.merchant_id AND p.branch_id=sm.branch_id
      WHERE sm.merchant_id=? AND sm.branch_id=? AND sm.created_at<=?
        AND sm.quantity_value>0 AND sm.movement_type IN ('opening','purchase','transfer')
        AND (sm.reference_type IS NULL OR sm.reference_type<>'purchase_invoice' OR p.status='received')
      ORDER BY sm.created_at,sm.id
    ''',
          variables: [
            Variable.withString(m),
            Variable.withString(b),
            Variable.withInt(stamp),
          ],
        )
        .get();
    final first = <String, DateTime>{}, last = <String, DateTime>{};
    for (final row in movements) {
      final id = row.read<String>('product_id'),
          at = DateTime.fromMillisecondsSinceEpoch(
            row.read<int>('created_at') * 1000,
            isUtc: true,
          );
      first.putIfAbsent(id, () => at);
      last[id] = at;
    }
    final result = <SlowItem>[];
    for (final p in products) {
      final s = stockByProduct[p.id];
      if (s == null || s.currentQuantityValue <= BigInt.zero) {
        continue;
      }
      final qty = Quantity(
        s.currentQuantityValue.toInt(),
        scale: s.quantityScale,
      );
      final ageFrom = latestSale[p.id] ?? first[p.id];
      final days = ageFrom == null
          ? null
          : today.difference(BusinessTimeZone.dateAt(ageFrom, zone)).inDays;
      final estimated = s.inventoryValue == null || s.needsValuationReview;
      final BigInt? inventoryValue = s.inventoryValue?.isNegative == true
          ? null
          : s.inventoryValue ??
                (s.averageCost > 0
                    ? StockValuation.valueAtUnitCost(qty, s.averageCost)
                    : null);
      result.add(
        SlowItem(
          productId: p.id,
          name: p.name,
          baseQuantity: qty.rescaleExact(_scale).rawValue,
          exposureMinor: inventoryValue == null
              ? null
              : StockValuation.toMinorUnits(inventoryValue),
          estimated: estimated,
          days: days,
          lastSale: latestSale[p.id],
          firstSupply: first[p.id],
          lastSupply: last[p.id],
          seasonal: exclusions[p.id]?['seasonal'] == true,
          sellingPriceMinor: p.defaultSellingPrice,
          minSellingPriceMinor: p.minSellingPrice,
        ),
      );
    }
    result.sort((a, b) {
      if (a.isSlow != b.isSlow) {
        return a.isSlow ? -1 : 1;
      }
      final value = (b.exposureMinor ?? -1).compareTo(a.exposureMinor ?? -1);
      return value != 0 ? value : a.name.compareTo(b.name);
    });
    return result;
  }

  Future<void> _requireProduct(String id) async {
    final exists =
        await (scope.db.select(scope.db.products)..where(
              (p) =>
                  p.id.equals(id) &
                  p.merchantId.equals(scope.merchantId) &
                  (p.branchId.equals(scope.branchId) | p.branchId.isNull()) &
                  p.isActive.equals(true),
            ))
            .getSingleOrNull();
    if (exists == null) {
      throw StateError('Unknown branch product');
    }
  }

  Future<void> setSeasonal(String productId, bool seasonal) async {
    await _manage();
    await _requireProduct(productId);
    await scope.db.transaction(() async {
      await _manage();
      await _requireProduct(productId);
      final old =
          await scope.read('stock_exclusions', productId) ??
          <String, dynamic>{};
      await scope.put('stock_exclusions', productId, {
        ...old,
        'seasonal': seasonal,
        'updated_at': DateTime.now().toUtc().toIso8601String(),
        'updated_by': scope.userId,
      });
    });
  }

  Future<void> pausePurchasing(
    String productId, {
    required DateTime until,
    DateTime? now,
  }) async {
    await _manage();
    await _requireProduct(productId);
    final time = (now ?? DateTime.now()).toUtc();
    if (!until.toUtc().isAfter(time)) {
      throw ArgumentError('Pause end must be in the future');
    }
    await scope.db.transaction(() async {
      await _manage();
      await _requireProduct(productId);
      final old =
          await scope.read('stock_exclusions', productId) ??
          <String, dynamic>{};
      await scope.put('stock_exclusions', productId, {
        ...old,
        'pause_until': until.toUtc().toIso8601String(),
        'updated_at': time.toIso8601String(),
        'updated_by': scope.userId,
      });
    });
  }

  Future<void> clearPause(String productId) async {
    await _manage();
    await _requireProduct(productId);
    await scope.db.transaction(() async {
      await _manage();
      await _requireProduct(productId);
      final old =
          await scope.read('stock_exclusions', productId) ??
          <String, dynamic>{};
      await scope.put('stock_exclusions', productId, {
        ...old,
        'pause_until': null,
        'updated_at': DateTime.now().toUtc().toIso8601String(),
        'updated_by': scope.userId,
      });
    });
  }

  Future<Set<String>> pausedProducts(DateTime now) async {
    await scope.require(ValueFeature.slowStock, AppCapability.viewInventory);
    final result = <String>{};
    for (final row in await scope.rows('stock_exclusions')) {
      final until = DateTime.tryParse('${row['pause_until']}');
      if (until != null && until.isAfter(now.toUtc())) {
        result.add(row['id'] as String);
      }
    }
    return result;
  }

  Future<DiscountSimulation> simulateDiscount(
    String productId,
    int discountBps,
  ) async {
    await _view();
    if (discountBps < 0 || discountBps > 10000) {
      throw ArgumentError('Invalid discount');
    }
    final p =
        await (scope.db.select(scope.db.products)..where(
              (p) =>
                  p.id.equals(productId) &
                  p.merchantId.equals(scope.merchantId) &
                  (p.branchId.equals(scope.branchId) | p.branchId.isNull()),
            ))
            .getSingle();
    final setting = await (scope.db.select(
      scope.db.merchantSettings,
    )..where((s) => s.merchantId.equals(scope.merchantId))).getSingleOrNull();
    final gross =
        (BigInt.from(p.defaultSellingPrice) *
                BigInt.from(10000 - discountBps) ~/
                BigInt.from(10000))
            .toInt();
    final rate =
        setting != null &&
            setting.taxesEnabled &&
            setting.pricesIncludeTax &&
            p.isTaxable
        ? setting.defaultTaxRateBasisPoints
        : 0;
    final tax = StockValuation.roundRatio(
      BigInt.from(gross) * BigInt.from(rate),
      BigInt.from(10000 + rate),
    ).toInt();
    int? replacement;
    try {
      final valid =
          (await ReplacementPricing(
              scope,
            ).validQuotes()).where((q) => q.productId == productId).toList()
            ..sort((a, b) => b.observedAt.compareTo(a.observedAt));
      replacement = valid.firstOrNull?.unitCostMinor;
    } on StateError {
      // Replacement prices remain hidden when the source feature is unavailable.
    }
    return DiscountSimulation(
      grossMinor: gross,
      netMinor: gross - tax,
      floorMinor: p.minSellingPrice,
      replacementMinor: replacement,
    );
  }

  Future<String> createAction(
    String productId, {
    required String kind,
    required int targetBase,
    required DateTime reviewAt,
    String? requestingBranch,
    DateTime? now,
  }) async {
    await _manage();
    if (!{
          'discount',
          'bundle',
          'supplier_return',
          'transfer_review',
        }.contains(kind) ||
        targetBase <= 0) {
      throw ArgumentError('Invalid action');
    }
    final at = (now ?? DateTime.now()).toUtc();
    if (!reviewAt.isAfter(at)) {
      throw ArgumentError('Invalid review date');
    }
    return scope.db.transaction(() async {
      await _manage();
      final item = (await _rank(at))
          .where((item) => item.productId == productId)
          .firstOrNull;
      if (item == null || targetBase > item.baseQuantity) {
        throw StateError('Stock changed');
      }
      final destination = requestingBranch?.trim();
      if (kind == 'transfer_review') {
        final here =
            await (scope.db.select(scope.db.branches)..where(
                  (r) =>
                      r.id.equals(scope.branchId) &
                      r.merchantId.equals(scope.merchantId),
                ))
                .getSingle();
        if (destination == null ||
            destination.isEmpty ||
            destination.length > 80 ||
            [
              here.id,
              here.name,
              here.branchCode,
            ].any((n) => n.trim().toLowerCase() == destination.toLowerCase())) {
          throw ArgumentError('Specify the other branch requesting stock');
        }
      }
      final id = _uuid.v4();
      await scope.put('stock_actions', id, {
        'product_id': productId,
        'kind': kind,
        if (kind == 'transfer_review') 'requested_by_branch': destination,
        'opening_base': item.baseQuantity,
        'target_base': targetBase,
        'opening_value_minor': item.exposureMinor,
        'created_at': at.toIso8601String(),
        'review_at': reviewAt.toUtc().toIso8601String(),
        'created_by': scope.userId,
        'links': <Map<String, dynamic>>[],
      });
      return id;
    });
  }

  Future<List<Map<String, dynamic>>> actions() async {
    await _view();
    return scope.rows('stock_actions');
  }

  Future<List<Map<String, dynamic>>> saleOptions(String actionId) async {
    await _manage();
    final action = await scope.read('stock_actions', actionId);
    if (action == null) {
      throw StateError('Action missing');
    }
    final after =
        DateTime.parse(action['created_at'] as String).millisecondsSinceEpoch ~/
        1000;
    final rows = await scope.db
        .customSelect(
          '''
      SELECT i.id,i.quantity_value,i.quantity_scale,i.base_unit_multiplier,s.invoice_number,s.created_at
      FROM sale_items i JOIN sales s ON s.id=i.sale_id
      WHERE s.merchant_id=? AND s.branch_id=? AND s.status='completed' AND i.product_id=? AND s.created_at>=?
      ORDER BY s.created_at DESC,i.id LIMIT 100
    ''',
          variables: [
            Variable.withString(scope.merchantId),
            Variable.withString(scope.branchId),
            Variable.withString(action['product_id'] as String),
            Variable.withInt(after),
          ],
        )
        .get();
    return rows.map((r) => r.data).toList();
  }

  Future<void> linkSale(
    String actionId,
    String saleItemId, {
    required int baseQuantity,
  }) async {
    await _manage();
    if (baseQuantity <= 0) {
      throw ArgumentError('Invalid quantity');
    }
    await scope.db.transaction(() async {
      await _manage();
      final action = await scope.read('stock_actions', actionId);
      if (action == null) {
        throw StateError('Action missing');
      }
      final links = List<Map<String, dynamic>>.from(
        (action['links'] as List).map(
          (e) => Map<String, dynamic>.from(e as Map),
        ),
      );
      final prior = links
          .where((e) => e['sale_item_id'] == saleItemId)
          .firstOrNull;
      if (prior != null) {
        if (prior['base_quantity'] != baseQuantity) {
          throw StateError('Link differs');
        }
        return;
      }
      final options = await saleOptions(actionId);
      final sale = options
          .where((line) => line['id'] == saleItemId)
          .firstOrNull;
      if (sale == null) {
        throw StateError('Sale is outside the action');
      }
      final used = links.fold<int>(
        0,
        (sum, e) => sum + (e['base_quantity'] as int),
      );
      if (used + baseQuantity > (action['target_base'] as int)) {
        throw StateError('Action target exceeded');
      }
      final all = await scope.rows('stock_actions');
      final already = all.fold<int>(
        0,
        (sum, a) =>
            sum +
            (a['links'] as List? ?? []).fold<int>(
              0,
              (total, l) =>
                  total +
                  (l['sale_item_id'] == saleItemId
                      ? (l['base_quantity'] as int)
                      : 0),
            ),
      );
      final total = _base(
        sale['quantity_value'] as int,
        sale['quantity_scale'] as int,
        sale['base_unit_multiplier'] as int,
      );
      final returns = await scope.db
          .customSelect(
            '''
        SELECT i.quantity,i.quantity_scale,i.base_unit_multiplier FROM return_items i JOIN returns r ON r.id=i.return_id
        WHERE i.source_invoice_item_id=? AND r.merchant_id=? AND r.branch_id=? AND r.return_type='sale_return'
      ''',
            variables: [
              Variable.withString(saleItemId),
              Variable.withString(scope.merchantId),
              Variable.withString(scope.branchId),
            ],
          )
          .get();
      final returned = returns.fold<int>(
        0,
        (n, r) =>
            n +
            _base(
              r.read<int>('quantity'),
              r.readNullable<int>('quantity_scale') ?? 1000,
              r.read<int>('base_unit_multiplier'),
            ),
      );
      if (already + baseQuantity > math.max(0, total - returned)) {
        throw StateError('Sale line already linked or returned');
      }
      links.add({
        'sale_item_id': saleItemId,
        'base_quantity': baseQuantity,
        'linked_by': scope.userId,
        'linked_at': DateTime.now().toUtc().toIso8601String(),
      });
      await scope.put('stock_actions', actionId, {...action, 'links': links});
    });
  }

  /// Quantities are not added across incompatible product units. Net sale
  /// value and cash use the same evidence as the owner report.
  Future<EvidenceTotals> lastThirtyDays({DateTime? asOf}) async {
    await _view();
    await scope.require(ValueFeature.slowStock, AppCapability.viewReports);
    final now = (asOf ?? DateTime.now()).toUtc();
    return scope.db.transaction(() async {
      final result = await readLinkedSales(
        scope,
        start: now.subtract(const Duration(days: 30)),
        end: now.add(const Duration(seconds: 1)),
        now: now,
        requested: const {},
        moved: await _linkedQuantities(now),
      );
      return result.totals;
    });
  }

  /// Net linked quantities, in millionths of a base unit, for de-duplication.
  Future<Map<String, int>> _linkedQuantities(DateTime asOf) async {
    final grouped = <String, int>{};
    for (final action in await scope.rows('stock_actions')) {
      if (DateTime.parse(action['created_at'] as String).isAfter(asOf)) {
        continue;
      }
      for (final raw in action['links'] as List? ?? []) {
        final link = Map<String, dynamic>.from(raw as Map);
        final linkedAt = DateTime.tryParse('${link['linked_at']}');
        if (linkedAt == null || linkedAt.isAfter(asOf.toUtc())) {
          continue;
        }
        final id = link['sale_item_id'] as String;
        grouped[id] = (grouped[id] ?? 0) + (link['base_quantity'] as int);
      }
    }
    return grouped;
  }

  Future<Map<String, int>> attributedUnits(DateTime asOf) async {
    await _view();
    final m = scope.merchantId,
        b = scope.branchId,
        stamp = asOf.toUtc().millisecondsSinceEpoch ~/ 1000;
    final grouped = await _linkedQuantities(asOf);
    final result = <String, int>{};
    for (final e in grouped.entries) {
      final lines = await scope.db
          .customSelect(
            '''
        SELECT i.quantity_value,i.quantity_scale,i.base_unit_multiplier,s.status
        FROM sale_items i JOIN sales s ON s.id=i.sale_id
        WHERE i.id=? AND s.merchant_id=? AND s.branch_id=? AND s.created_at<=?
      ''',
            variables: [
              Variable.withString(e.key),
              Variable.withString(m),
              Variable.withString(b),
              Variable.withInt(stamp),
            ],
          )
          .get();
      if (lines.isEmpty || lines.single.read<String>('status') != 'completed') {
        continue;
      }
      final l = lines.single;
      final total = _base(
        l.read<int>('quantity_value'),
        l.read<int>('quantity_scale'),
        l.read<int>('base_unit_multiplier'),
      );
      final returns = await scope.db
          .customSelect(
            '''
        SELECT i.quantity,i.quantity_scale,i.base_unit_multiplier FROM return_items i JOIN returns r ON r.id=i.return_id
        WHERE i.source_invoice_item_id=? AND r.merchant_id=? AND r.branch_id=? AND r.return_type='sale_return' AND r.created_at<=?
      ''',
            variables: [
              Variable.withString(e.key),
              Variable.withString(m),
              Variable.withString(b),
              Variable.withInt(stamp),
            ],
          )
          .get();
      final returned = returns.fold<int>(
        0,
        (n, r) =>
            n +
            _base(
              r.read<int>('quantity'),
              r.readNullable<int>('quantity_scale') ?? 1000,
              r.read<int>('base_unit_multiplier'),
            ),
      );
      final net = math.max(0, math.min(e.value, total - returned));
      if (net > 0) {
        result[e.key] = net;
      }
    }
    return result;
  }
}
