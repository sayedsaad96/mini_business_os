import 'dart:convert';
import 'dart:math' as math;

import 'package:crypto/crypto.dart';
import 'package:drift/drift.dart';

import '../../../../core/money/money.dart';
import '../../../../core/quantity/quantity.dart';
import '../../../auth/domain/models/app_capability.dart';
import '../../../commercial/domain/feature_access.dart';
import '../../../inventory/domain/services/slow_stock.dart';
import '../../../products/domain/services/replacement_pricing.dart';
import '../../../sales/domain/services/missed_demand.dart';

const _scale = 1000000;
const _limit = 9007199254740991;

class PlanBudget {
  const PlanBudget(this.gross, {this.reserve = 0, this.obligations = 0});
  final int gross, reserve, obligations;
  int get free {
    if ([gross, reserve, obligations].any((v) => v < 0 || v > _limit)) {
      throw ArgumentError('Invalid budget');
    }
    return (Money(gross) - Money(reserve) - Money(obligations))
        .clampAtZero()
        .minorUnits;
  }

  Map<String, int> toJson() => {
    'gross': gross,
    'reserve': reserve,
    'obligations': obligations,
  };
  factory PlanBudget.fromJson(Map<String, dynamic> data) => PlanBudget(
    data['gross'] as int,
    reserve: data['reserve'] as int,
    obligations: data['obligations'] as int,
  );
}

/// Stock and sales use millionths of a base unit. Orders are whole supplier packs.
class OrderRules {
  const OrderRules({
    this.lead = 3,
    this.safety = 1,
    this.review = 3,
    this.incoming = 0,
    this.minimum = 1,
    this.trial = 0,
    this.pack = 0,
    this.supplier,
  });
  final int lead, safety, review, incoming, minimum, trial, pack;
  final String? supplier;
  Map<String, dynamic> toJson() => {
    'lead': lead,
    'safety': safety,
    'review': review,
    'incoming': incoming,
    'minimum': minimum,
    'trial': trial,
    'pack': pack,
    'supplier': supplier,
  };
  factory OrderRules.fromJson(Map<String, dynamic> data) => OrderRules(
    lead: data['lead'] as int,
    safety: data['safety'] as int,
    review: data['review'] as int,
    incoming: data['incoming'] as int,
    minimum: data['minimum'] as int,
    trial: data['trial'] as int,
    pack: data['pack'] as int,
    supplier: data['supplier'] as String?,
  );
  int shortage({required int sold, required int days, required int stock}) {
    if (days < 1 ||
        days > 28 ||
        [lead, safety, review].any((n) => n < 0 || n > 365) ||
        [incoming, minimum, trial, pack].any((n) => n < 0 || n > 1000000000)) {
      throw ArgumentError('Invalid order assumptions');
    }
    final denominator = BigInt.from(days * _scale);
    final target = sold > 0
        ? BigInt.from(sold) * BigInt.from(lead + safety + review)
        : BigInt.from(trial) * denominator;
    final need =
        target -
        BigInt.from(stock) * BigInt.from(days) -
        BigInt.from(incoming) * denominator;
    return need <= BigInt.zero
        ? 0
        : ((need + denominator - BigInt.one) ~/ denominator).toInt();
  }

  int units(int need, int size, int packCost, int cash) {
    if (need <= 0 || size <= 0 || packCost <= 0 || cash < packCost) {
      return 0;
    }
    final affordable = cash ~/ packCost;
    final packs = math.min(
      affordable,
      (math.max(need, minimum) + size - 1) ~/ size,
    );
    if (BigInt.from(packs) * BigInt.from(size) > BigInt.from(_limit)) {
      throw RangeError('Excessive quantity');
    }
    return packs * size < minimum ? 0 : packs * size;
  }
}

class PlanLine {
  PlanLine({
    required this.id,
    required this.name,
    required this.stock,
    required this.stockAt,
    required this.sold,
    required this.days,
    required this.requests,
    required this.netPrice,
    required this.rules,
    required this.offers,
    this.paused = false,
  });
  final String id, name;
  final String? stockAt;
  final int stock, sold, requests, netPrice;
  final int? days;
  final OrderRules rules;
  final List<ReplacementQuote> offers;
  final bool paused;
  ReplacementQuote? get quote => rules.supplier == null
      ? offers.firstOrNull
      : offers.where((q) => q.supplierId == rules.supplier).firstOrNull;
  int get need => rules.shortage(sold: sold, days: days ?? 28, stock: stock);
  bool get urgent =>
      BigInt.from(sold) * BigInt.from(rules.lead) >
      (BigInt.from(stock) + BigInt.from(rules.incoming * _scale)) *
          BigInt.from(days ?? 28);
  int get margin => netPrice - (quote?.unitCostMinor ?? 0);
  int get size => rules.pack > 0 ? rules.pack : (quote?.packSize ?? 1);
  int get packCost {
    final q = quote;
    if (q == null || size % q.packSize != 0) {
      return 0;
    }
    final cost =
        (BigInt.from(q.packPriceMinor) -
            BigInt.from(q.discountMinor) +
            BigInt.from(q.freightMinor)) *
        BigInt.from(size ~/ q.packSize);
    return cost > BigInt.from(_limit) ? 0 : cost.toInt();
  }

  int units = 0;
  int get cost => units ~/ size * packCost;
  Map<String, dynamic> toJson() => {
    'product': id,
    'name': name,
    'stock': stock,
    'stock_at': stockAt,
    'sold': sold,
    'days': days,
    'requests': requests,
    'price': netPrice,
    'quote': quote?.toJson(),
    'need': need,
    'units': units,
    'cost': cost,
  };
}

class PurchaseBasket {
  PurchaseBasket._(
    this.budget,
    this.settings,
    this.lines,
    this.suppliers,
    this.at,
  );
  final PlanBudget budget;
  final Map<String, OrderRules> settings;
  final List<PlanLine> lines;
  final Map<String, String> suppliers;
  final DateTime at;
  int get total => lines.fold(0, (sum, line) => sum + line.cost);
  Map<String, List<PlanLine>> get groups {
    final groups = <String, List<PlanLine>>{};
    for (final line in lines.where((l) => l.units > 0)) {
      groups.putIfAbsent(line.quote!.supplierId, () => []).add(line);
    }
    return groups;
  }

  Map<String, dynamic> get data => {
    'budget': budget.toJson(),
    'settings': settings.map((k, v) => MapEntry(k, v.toJson())),
    'groups': groups.map(
      (id, rows) => MapEntry(id, {
        'name': suppliers[id],
        'items': rows.map((l) => l.toJson()).toList(),
      }),
    ),
    'total': total,
  };
  String get key => sha256.convert(utf8.encode(jsonEncode(data))).toString();
}

class PurchasePlanner {
  const PurchasePlanner(this.scope);
  final CommercialScope scope;
  Future<void> _access() =>
      scope.require(ValueFeature.purchasePlanner, AppCapability.createPurchase);

  Future<PurchaseBasket> calculate(
    PlanBudget budget,
    Map<String, OrderRules> settings,
  ) async {
    await _access();
    return scope.db.transaction(() => _calculate(budget, settings));
  }

  Future<PurchaseBasket> _calculate(
    PlanBudget budget,
    Map<String, OrderRules> settings,
  ) async {
    final db = scope.db;
    final now = DateTime.now().toUtc();
    final start = now.subtract(const Duration(days: 28));
    final m = scope.merchantId, b = scope.branchId;
    var cash = budget.free;
    final paused =
        await scope.allows(ValueFeature.slowStock, AppCapability.viewInventory)
        ? await SlowStockService(scope).pausedProducts(now)
        : const <String>{};
    final requests = await MissedDemandService(scope).openCounts();
    final offers = await ReplacementPricing(scope).validQuotes(now: now);
    final byProduct = <String, Map<String, ReplacementQuote>>{};
    offers.sort((a, b) => b.observedAt.compareTo(a.observedAt));
    for (final q in offers) {
      byProduct
          .putIfAbsent(q.productId, () => {})
          .putIfAbsent(q.supplierId, () => q);
    }
    final suppliers =
        await (db.select(db.suppliers)..where(
              (s) =>
                  s.merchantId.equals(m) &
                  s.branchId.equals(b) &
                  s.isActive.equals(true),
            ))
            .get();
    final products =
        await (db.select(db.products)..where(
              (p) =>
                  p.merchantId.equals(m) &
                  p.branchId.equals(b) &
                  p.isActive.equals(true),
            ))
            .get();
    final taxes = await (db.select(
      db.merchantSettings,
    )..where((s) => s.merchantId.equals(m))).getSingleOrNull();
    final levels = await (db.select(
      db.stockLevels,
    )..where((s) => s.merchantId.equals(m) & s.branchId.equals(b))).get();
    final onHand = {for (final level in levels) level.productId: level};
    if (onHand.length != levels.length) {
      throw StateError('Ambiguous stock level');
    }
    final sold = <String, int>{};
    final args = [
      Variable.withString(m),
      Variable.withString(b),
      Variable.withDateTime(start),
      Variable.withDateTime(now),
    ];
    final rows = await db
        .customSelect(
          '''
      SELECT i.product_id id,i.quantity_value qty,i.quantity_scale scale,i.base_unit_multiplier mul
      FROM sale_items i JOIN sales s ON s.id=i.sale_id
      WHERE s.merchant_id=? AND s.branch_id=? AND s.created_at>? AND s.created_at<=? AND s.status='completed'
      UNION ALL
      SELECT i.product_id,-i.quantity,coalesce(i.quantity_scale,1000),i.base_unit_multiplier
      FROM return_items i JOIN returns r ON r.id=i.return_id
      LEFT JOIN sales s ON s.id=r.source_invoice_id
      WHERE r.merchant_id=? AND r.branch_id=? AND r.created_at>? AND r.created_at<=?
        AND r.return_type='sale_return' AND (s.status IS NULL OR s.status='completed')
      ''',
          variables: [...args, ...args],
        )
        .get();
    for (final r in rows) {
      final id = r.read<String>('id');
      final qty = Quantity(
        r.read<int>('qty'),
        scale: r.read<int>('scale'),
      ).rescaleExact(_scale, multiplier: r.read<int>('mul'));
      sold[id] = (sold[id] ?? 0) + qty.rawValue;
    }
    final available = await _availability(start, now);
    final lines = <PlanLine>[];
    for (final p in products) {
      final level = onHand[p.id];
      final stock = level == null
          ? 0
          : Quantity(
              level.currentQuantityValue.toInt(),
              scale: level.quantityScale,
            ).rescaleExact(_scale).rawValue;
      final quotes = byProduct[p.id]?.values.toList() ?? <ReplacementQuote>[];
      quotes.sort((a, b) {
        final cost = a.unitCostMinor.compareTo(b.unitCostMinor);
        return cost != 0 ? cost : a.supplierId.compareTo(b.supplierId);
      });
      final rate =
          taxes != null &&
              taxes.taxesEnabled &&
              taxes.pricesIncludeTax &&
              p.isTaxable
          ? taxes.defaultTaxRateBasisPoints
          : 0;
      final price =
          (BigInt.from(p.defaultSellingPrice) *
                  BigInt.from(10000) ~/
                  BigInt.from(10000 + rate))
              .toInt();
      final history = available[p.id];
      final days =
          history != null && history.balance == stock && history.days > 0
          ? history.days
          : null;
      lines.add(
        PlanLine(
          id: p.id,
          name: p.name,
          stock: stock,
          stockAt: level?.updatedAt.toUtc().toIso8601String(),
          sold: math.max(0, sold[p.id] ?? 0),
          days: days,
          requests: requests[p.id] ?? 0,
          netPrice: price,
          rules: settings[p.id] ?? const OrderRules(),
          offers: quotes,
          paused: paused.contains(p.id),
        ),
      );
    }
    lines.sort((a, b) {
      if (a.urgent != b.urgent) {
        return a.urgent ? -1 : 1;
      }
      final requests = b.requests.compareTo(a.requests);
      if (requests != 0) {
        return requests;
      }
      final margin = b.margin.compareTo(a.margin);
      return margin != 0 ? margin : a.id.compareTo(b.id);
    });
    for (final line in lines) {
      if (line.paused) continue;
      line.units = line.rules.units(line.need, line.size, line.packCost, cash);
      cash -= line.cost;
    }
    return PurchaseBasket._(
      budget,
      Map.unmodifiable(settings),
      List.unmodifiable(lines),
      {for (final s in suppliers) s.id: s.name},
      now,
    );
  }

  // Only trust days with a reconstructable history and a matching closing balance.
  Future<Map<String, ({int balance, int days})>> _availability(
    DateTime start,
    DateTime now,
  ) async {
    final db = scope.db;
    final rows =
        await (db.select(db.stockMovements)
              ..where(
                (r) =>
                    r.merchantId.equals(scope.merchantId) &
                    r.branchId.equals(scope.branchId) &
                    r.createdAt.isSmallerOrEqualValue(now),
              )
              ..orderBy([
                (r) => OrderingTerm.asc(r.createdAt),
                (r) => OrderingTerm.asc(r.id),
              ]))
            .get();
    final opening = <String, int>{};
    final changes = <String, List<int>>{};
    for (final r in rows) {
      final id = r.productId;
      final n = Quantity(
        r.quantityValue.toInt(),
        scale: r.quantityScale,
      ).rescaleExact(_scale).rawValue;
      if (!r.createdAt.isAfter(start)) {
        opening[id] = (opening[id] ?? 0) + n;
      } else {
        final day = math.min(27, r.createdAt.difference(start).inDays);
        changes.putIfAbsent(id, () => List.filled(28, 0))[day] += n;
      }
    }
    final result = <String, ({int balance, int days})>{};
    for (final entry in opening.entries) {
      var balance = entry.value, days = 0;
      for (var i = 0; i < 28; i++) {
        final before = balance;
        balance += changes[entry.key]?[i] ?? 0;
        if (before > 0 || balance > 0) {
          days++;
        }
      }
      result[entry.key] = (balance: balance, days: days);
    }
    return result;
  }

  Future<List<Map<String, dynamic>>> drafts() async {
    await _access();
    await scope.require(
      ValueFeature.replacementCost,
      AppCapability.viewProfitReports,
    );
    return scope.rows('purchase_drafts');
  }

  Future<String> save(PurchaseBasket basket) async {
    await _access();
    return scope.db.transaction(() async {
      final checked = await _calculate(basket.budget, basket.settings);
      if (checked.total <= 0 || basket.key != checked.key) {
        throw StateError('Stale or empty basket');
      }
      final id = checked.key;
      if (await scope.read('purchase_drafts', id) == null) {
        await scope.put('purchase_drafts', id, {
          ...checked.data,
          'created_at': checked.at.toIso8601String(),
          'created_by': scope.userId,
        });
      }
      return id;
    });
  }

  Future<void> approve(String id) async {
    await _access();
    await scope.db.transaction(() async {
      final saved = await scope.read('purchase_drafts', id);
      if (saved == null) {
        throw StateError('Unknown draft');
      }
      if (saved['approved_at'] != null) {
        return;
      }
      final basket = await _calculate(
        PlanBudget.fromJson(saved['budget'] as Map<String, dynamic>),
        readRules(saved),
      );
      if (basket.key != id) {
        throw StateError('Stale draft');
      }
      await scope.put('purchase_drafts', id, {
        ...basket.data,
        'created_at': saved['created_at'],
        'created_by': saved['created_by'],
        'approved_at': basket.at.toIso8601String(),
        'approved_by': scope.userId,
      });
    });
  }

  static Map<String, OrderRules> readRules(Map<String, dynamic> saved) =>
      (saved['settings'] as Map<String, dynamic>).map(
        (k, v) => MapEntry(k, OrderRules.fromJson(v as Map<String, dynamic>)),
      );
}
