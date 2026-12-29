import 'dart:math' as math;

import 'package:drift/drift.dart';
import 'package:uuid/uuid.dart';

import '../../../../core/quantity/quantity.dart';
import '../../../auth/domain/models/app_capability.dart';
import '../../../commercial/domain/feature_access.dart';

class MissInput {
  const MissInput({
    required this.name,
    required this.quantity,
    required this.scale,
    this.productId,
    this.unitId,
    this.unitName = '',
    this.baseMultiplier = 1,
    this.priceMinor,
    this.reason = 'out_of_stock',
    this.phone,
    this.contactConsent = false,
  });
  final String name;
  final String? productId, unitId, phone;
  final String unitName, reason;
  final int quantity, scale, baseMultiplier;
  final int? priceMinor;
  final bool contactConsent;
}

/// All quantities used for matching are exact fixed-scale base-unit integers.
class MissedDemandService {
  MissedDemandService(this.scope);
  final CommercialScope scope;
  static const int _baseScale = 1000000;
  static const _uuid = Uuid();

  Future<void> _require(AppCapability capability) =>
      scope.require(ValueFeature.lostSales, capability);
  int _base(int raw, int scale, int multiplier) => Quantity(
    raw,
    scale: scale,
  ).rescaleExact(_baseScale, multiplier: multiplier).rawValue;

  Future<String> recordMiss(MissInput input, {String? requestId}) async {
    await _require(AppCapability.createSale);
    if (input.name.trim().isEmpty ||
        input.name.trim().length > 200 ||
        input.quantity <= 0 ||
        input.scale <= 0 ||
        input.baseMultiplier <= 0 ||
        (input.priceMinor != null && input.priceMinor! < 0)) {
      throw ArgumentError('Invalid demand');
    }
    if (!{'out_of_stock', 'price', 'other'}.contains(input.reason)) {
      throw ArgumentError('Invalid reason');
    }
    final phone = input.phone?.trim();
    if (phone != null && phone.isNotEmpty && !input.contactConsent) {
      throw ArgumentError('Contact requires consent');
    }
    final base = _base(input.quantity, input.scale, input.baseMultiplier);
    if (input.productId != null) {
      await _verifyProduct(input.productId!);
      if (input.unitId != null) {
        final units = await scope.db
            .customSelect(
              '''SELECT u.scale, CASE WHEN p.base_unit_id=u.id THEN 1 ELSE pu.conversion_factor END AS factor
          FROM products p JOIN units u ON u.id=? LEFT JOIN product_units pu ON pu.product_id=p.id AND pu.unit_id=u.id
          WHERE p.id=? AND p.merchant_id=? AND (p.branch_id IS NULL OR p.branch_id=?)''',
              variables: [
                Variable.withString(input.unitId!),
                Variable.withString(input.productId!),
                Variable.withString(scope.merchantId),
                Variable.withString(scope.branchId),
              ],
            )
            .get();
        if (units.isEmpty ||
            units.single.readNullable<int>('factor') != input.baseMultiplier ||
            units.single.read<int>('scale') != input.scale) {
          throw ArgumentError('Invalid product unit');
        }
      } else if (input.baseMultiplier != 1) {
        throw ArgumentError('Unknown unit');
      }
    }
    final id = requestId ?? _uuid.v4();
    final now = DateTime.now().toUtc().toIso8601String();
    final values = <String, dynamic>{
      'name': input.name.trim(),
      'product_id': input.productId,
      'unit_id': input.unitId,
      'unit_name': input.unitName,
      'quantity': input.quantity,
      'scale': input.scale,
      'base_multiplier': input.baseMultiplier,
      'base_quantity': base,
      'price_minor': input.priceMinor,
      'reason': input.reason,
      'phone': phone?.isEmpty == true ? null : phone,
      'contact_consent': input.contactConsent,
    };
    await scope.db.transaction(() async {
      final prior = await scope.read('missed_demands', id);
      if (prior != null) {
        if (values.entries.any((e) => prior[e.key] != e.value)) {
          throw StateError('Demand retry conflict');
        }
        return;
      }
      await scope.put('missed_demands', id, {
        ...values,
        'status': 'open',
        'created_at': now,
        'history': [
          {'status': 'open', 'at': now, 'user_id': scope.userId},
        ],
      });
    });
    return id;
  }

  Future<void> _verifyProduct(String productId) async {
    final rows = await scope.db
        .customSelect(
          'SELECT id FROM products WHERE id = ? AND merchant_id = ? AND (branch_id IS NULL OR branch_id = ?)',
          variables: [
            Variable.withString(productId),
            Variable.withString(scope.merchantId),
            Variable.withString(scope.branchId),
          ],
        )
        .get();
    if (rows.isEmpty) {
      throw StateError('Product not found in scope');
    }
  }

  Future<List<Map<String, dynamic>>> list({int? days}) async {
    await _require(AppCapability.viewReports);
    final all = await scope.rows('missed_demands');
    final cutoff = days == null
        ? null
        : DateTime.now().toUtc().subtract(Duration(days: days));
    return all
        .where(
          (r) =>
              cutoff == null ||
              (DateTime.tryParse('${r['created_at']}')?.isAfter(cutoff) ??
                  false),
        )
        .toList();
  }

  Future<void> mapProduct(String id, String productId) async {
    await _require(AppCapability.manageProducts);
    await _verifyProduct(productId);
    await scope.db.transaction(() async {
      final row = await scope.read('missed_demands', id);
      if (row == null) {
        throw StateError('Demand not found');
      }
      if (row['product_id'] != null && row['product_id'] != productId) {
        throw StateError('Demand already mapped');
      }
      final units = await scope.db
          .customSelect(
            'SELECT u.id, u.name, u.symbol, u.scale FROM products p JOIN units u ON u.id=p.base_unit_id WHERE p.id=? AND p.merchant_id=? AND (p.branch_id IS NULL OR p.branch_id=?)',
            variables: [
              Variable.withString(productId),
              Variable.withString(scope.merchantId),
              Variable.withString(scope.branchId),
            ],
          )
          .get();
      if (units.isEmpty) {
        throw StateError('Product unit missing');
      }
      final u = units.single;
      final oldUnit = (row['unit_name'] as String? ?? '').trim().toLowerCase();
      if (oldUnit.isNotEmpty &&
          oldUnit != u.read<String>('name').toLowerCase() &&
          oldUnit != u.read<String>('symbol').toLowerCase()) {
        throw StateError('Unit requires manual review');
      }
      Quantity(
        row['quantity'] as int,
        scale: row['scale'] as int,
      ).rescaleExact(u.read<int>('scale'));
      final now = DateTime.now().toUtc().toIso8601String();
      await scope.put('missed_demands', id, {
        ...row,
        'product_id': productId,
        'unit_id': u.read<String>('id'),
        'history': [
          ...?row['history'] as List?,
          {
            'action': 'map_product',
            'product_id': productId,
            'at': now,
            'user_id': scope.userId,
          },
        ],
      });
    });
  }

  Future<void> setStatus(String id, String status) async {
    await _require(AppCapability.createSale);
    if (!{'open', 'available', 'closed'}.contains(status)) {
      throw ArgumentError('Invalid manual status');
    }
    await scope.db.transaction(() async {
      final row = await scope.read('missed_demands', id);
      if (row == null) {
        throw StateError('Demand not found');
      }
      if (status == 'available' &&
          (row['product_id'] is! String ||
              !await _hasStock(row['product_id'] as String))) {
        throw StateError('No stock available');
      }
      final now = DateTime.now().toUtc().toIso8601String();
      await scope.put('missed_demands', id, {
        ...row,
        'status': status,
        'history': [
          ...?row['history'] as List?,
          {'status': status, 'at': now, 'user_id': scope.userId},
        ],
      });
    });
  }

  Future<Map<String, dynamic>> _line(String id) async {
    final rows = await scope.db
        .customSelect(
          '''SELECT i.*, s.status AS sale_status, s.created_at AS sold_at FROM sale_items i JOIN sales s ON s.id=i.sale_id
      WHERE i.id=? AND s.merchant_id=? AND s.branch_id=?''',
          variables: [
            Variable.withString(id),
            Variable.withString(scope.merchantId),
            Variable.withString(scope.branchId),
          ],
        )
        .get();
    if (rows.isEmpty) {
      throw StateError('Sale line not found');
    }
    return rows.single.data;
  }

  Future<({int base, int amount})> _netLine(Map<String, dynamic> line) async {
    if (line['sale_status'] != 'completed') {
      return (base: 0, amount: 0);
    }
    final base = _base(
      line['quantity_value'] as int,
      line['quantity_scale'] as int,
      line['base_unit_multiplier'] as int,
    );
    final returns = await scope.db
        .customSelect(
          '''SELECT ri.quantity, ri.quantity_scale, ri.base_unit_multiplier, ri.total_amount
      FROM return_items ri JOIN returns r ON r.id=ri.return_id
      WHERE ri.source_invoice_item_id=? AND r.merchant_id=? AND r.branch_id=? AND r.return_type='sale_return' ''',
          variables: [
            Variable.withString(line['id'] as String),
            Variable.withString(scope.merchantId),
            Variable.withString(scope.branchId),
          ],
        )
        .get();
    var returnedBase = 0, returnedAmount = 0;
    for (final r in returns) {
      returnedBase += _base(
        r.read<int>('quantity'),
        r.readNullable<int>('quantity_scale') ?? 1000,
        r.read<int>('base_unit_multiplier'),
      );
      returnedAmount += r.read<int>('total_amount');
    }
    final lineAmount =
        (line['line_net_amount'] as int?) ??
        ((line['total_price'] as int) -
            ((line['invoice_discount_share'] as int?) ?? 0));
    return (
      base: math.max(0, base - returnedBase),
      amount: math.max(0, lineAmount - returnedAmount),
    );
  }

  Future<void> allocate({
    required String id,
    required String demandId,
    required String saleItemId,
    required int quantity,
    required int scale,
    int baseMultiplier = 1,
  }) async {
    await _require(AppCapability.createSale);
    if (id.isEmpty || quantity <= 0 || scale <= 0 || baseMultiplier <= 0) {
      throw ArgumentError('Invalid allocation');
    }
    final base = _base(quantity, scale, baseMultiplier);
    await scope.db.transaction(() async {
      final prior = await scope.read('missed_sale_allocations', id);
      if (prior != null) {
        if (prior['demand_id'] != demandId ||
            prior['sale_item_id'] != saleItemId ||
            prior['base_quantity'] != base) {
          throw StateError('Allocation key conflict');
        }
        return;
      }
      final demand = await scope.read('missed_demands', demandId);
      if (demand == null ||
          demand['product_id'] == null ||
          demand['status'] == 'closed') {
        throw StateError('Demand not eligible');
      }
      final line = await _line(saleItemId);
      final opened =
          DateTime.parse(demand['created_at'] as String)
              .millisecondsSinceEpoch ~/
          1000;
      if ((line['sold_at'] as int) < opened) {
        throw StateError('Sale predates request');
      }
      if (line['quantity_scale'] != scale ||
          line['base_unit_multiplier'] != baseMultiplier) {
        throw ArgumentError('Unit does not match sale line');
      }
      if (line['product_id'] != demand['product_id']) {
        throw StateError('Product mismatch');
      }
      final net = await _netLine(line);
      final all = await scope.rows('missed_sale_allocations');
      final remaining = await _remainingAll([demand]);
      final lineUsed = all
          .where((a) => a['sale_item_id'] == saleItemId)
          .fold<int>(0, (n, a) => n + (a['base_quantity'] as int));
      if (base > (remaining[demandId] ?? 0) || lineUsed + base > net.base) {
        throw StateError('Quantity exceeds demand or sale line');
      }
      await scope.put('missed_sale_allocations', id, {
        'demand_id': demandId,
        'sale_item_id': saleItemId,
        'base_quantity': base,
        'created_at': DateTime.now().toUtc().toIso8601String(),
        'ordinal': all.where((a) => a['sale_item_id'] == saleItemId).length,
        'user_id': scope.userId,
      });
      await scope.put('missed_demands', demandId, {
        ...demand,
        'history': [
          ...?demand['history'] as List?,
          {
            'action': 'link_sale',
            'sale_item_id': saleItemId,
            'base_quantity': base,
            'at': DateTime.now().toUtc().toIso8601String(),
            'user_id': scope.userId,
          },
        ],
      });
    });
  }

  Future<bool> _hasStock(String productId) async {
    final rows = await scope.db
        .customSelect(
          'SELECT 1 AS ok FROM stock_levels WHERE merchant_id=? AND branch_id=? AND product_id=? AND current_quantity_value>0 LIMIT 1',
          variables: [
            Variable.withString(scope.merchantId),
            Variable.withString(scope.branchId),
            Variable.withString(productId),
          ],
        )
        .get();
    return rows.isNotEmpty;
  }

  Future<void> markAvailable(Iterable<String> ids) async {
    await _require(AppCapability.createPurchase);
    final idsSet = ids.toSet();
    await scope.db.transaction(() async {
      final demands = await scope.rows('missed_demands');
      final remaining = await _remainingAll(demands);
      for (final product in idsSet) {
        await _verifyProduct(product);
        if (!await _hasStock(product)) {
          continue;
        }
        for (final d in demands.where(
          (d) =>
              d['product_id'] == product &&
              d['status'] == 'open' &&
              d['reason'] == 'out_of_stock' &&
              (remaining[d['id']] ?? 0) > 0,
        )) {
          final now = DateTime.now().toUtc().toIso8601String();
          await scope.put('missed_demands', d['id'] as String, {
            ...d,
            'status': 'available',
            'history': [
              ...?d['history'] as List?,
              {'status': 'available', 'at': now, 'user_id': scope.userId},
            ],
          });
        }
      }
    });
  }

  Future<Map<String, int>> _remainingAll(
    List<Map<String, dynamic>> demands,
  ) async {
    final all = await scope.rows('missed_sale_allocations');
    final used = <String, int>{};
    final grouped = <String, List<Map<String, dynamic>>>{};
    for (final a in all) {
      grouped.putIfAbsent(a['sale_item_id'] as String, () => []).add(a);
    }
    for (final entry in grouped.entries) {
      var capacity = (await _netLine(await _line(entry.key))).base;
      entry.value.sort((a, b) {
        final ordinal = ((a['ordinal'] as int?) ?? 0).compareTo(
          (b['ordinal'] as int?) ?? 0,
        );
        if (ordinal != 0) {
          return ordinal;
        }
        final c = ('${a['created_at']}').compareTo('${b['created_at']}');
        return c != 0 ? c : ('${a['id']}').compareTo('${b['id']}');
      });
      for (final a in entry.value) {
        final share = math.min(capacity, a['base_quantity'] as int);
        final id = a['demand_id'] as String;
        used[id] = (used[id] ?? 0) + share;
        capacity -= share;
      }
    }
    return {
      for (final d in demands)
        d['id'] as String: math.max(
          0,
          (d['base_quantity'] as int) - (used[d['id']] ?? 0),
        ),
    };
  }

  Future<Set<String>> availableDemandIds() async {
    await _require(AppCapability.viewReports);
    final demands = await scope.rows('missed_demands');
    final stock = await scope.db
        .customSelect(
          'SELECT product_id FROM stock_levels WHERE merchant_id=? AND branch_id=? AND current_quantity_value>0',
          variables: [
            Variable.withString(scope.merchantId),
            Variable.withString(scope.branchId),
          ],
        )
        .get();
    final products = stock.map((r) => r.read<String>('product_id')).toSet();
    final remaining = await _remainingAll(demands);
    return {
      for (final d in demands)
        if (d['status'] == 'available' &&
            products.contains(d['product_id']) &&
            (remaining[d['id']] ?? 0) > 0)
          d['id'] as String,
    };
  }

  Future<Map<String, int>> remainingByDemand() async {
    await _require(AppCapability.viewReports);
    return _remainingAll(await scope.rows('missed_demands'));
  }

  Future<Map<String, int>> openCounts() async {
    await _require(AppCapability.viewReports);
    final demands = await scope.rows('missed_demands');
    final remaining = await _remainingAll(demands);
    final result = <String, int>{};
    for (final d in demands) {
      final id = d['product_id'];
      if (id is String &&
          d['reason'] == 'out_of_stock' &&
          d['status'] != 'closed' &&
          (remaining[d['id']] ?? 0) > 0) {
        result[id] = (result[id] ?? 0) + 1;
      }
    }
    return result;
  }

  Future<List<Map<String, dynamic>>> productOptions() async {
    await _require(AppCapability.manageProducts);
    final rows = await scope.db
        .customSelect(
          'SELECT id, name FROM products WHERE merchant_id = ? AND (branch_id IS NULL OR branch_id = ?) AND is_active = 1 ORDER BY name',
          variables: [
            Variable.withString(scope.merchantId),
            Variable.withString(scope.branchId),
          ],
        )
        .get();
    return rows.map((r) => r.data).toList();
  }

  Future<List<Map<String, dynamic>>> saleOptions(
    String productId, {
    required DateTime since,
  }) async {
    await _require(AppCapability.createSale);
    final rows = await scope.db
        .customSelect(
          "SELECT i.id, i.product_name, i.quantity_value, i.quantity_scale, i.base_unit_multiplier, i.unit_name, s.invoice_number FROM sale_items i JOIN sales s ON s.id=i.sale_id WHERE s.merchant_id=? AND s.branch_id=? AND s.status='completed' AND i.product_id=? AND s.created_at>=? ORDER BY s.created_at DESC LIMIT 100",
          variables: [
            Variable.withString(scope.merchantId),
            Variable.withString(scope.branchId),
            Variable.withString(productId),
            Variable.withDateTime(since),
          ],
        )
        .get();
    return rows.map((r) => r.data).toList();
  }

  Future<Map<String, int>> summary() async {
    await _require(AppCapability.viewReports);
    final demands = await scope.rows('missed_demands');
    final allocations = await scope.rows('missed_sale_allocations');
    final byLine = <String, List<Map<String, dynamic>>>{};
    for (final a in allocations) {
      byLine.putIfAbsent(a['sale_item_id'] as String, () => []).add(a);
    }
    var recovered = 0;
    for (final entry in byLine.entries) {
      final net = await _netLine(await _line(entry.key));
      if (net.base == 0) {
        continue;
      }
      final allocated = entry.value.fold<int>(
        0,
        (n, a) => n + (a['base_quantity'] as int),
      );
      recovered +=
          (BigInt.from(net.amount) *
                  BigInt.from(math.min(allocated, net.base)) ~/
                  BigInt.from(net.base))
              .toInt();
    }
    var available = 0;
    final remaining = await _remainingAll(demands);
    final stockByProduct = <String, bool>{};
    for (final demand in demands.where(
      (d) => d['status'] == 'available' && d['product_id'] is String,
    )) {
      final product = demand['product_id'] as String;
      stockByProduct[product] ??= await _hasStock(product);
      if (stockByProduct[product]! && (remaining[demand['id']] ?? 0) > 0) {
        available++;
      }
    }
    return {
      'requests': demands.length,
      'recovered_minor': recovered,
      'available': available,
    };
  }
}
