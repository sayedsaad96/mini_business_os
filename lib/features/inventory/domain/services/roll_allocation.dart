import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:uuid/uuid.dart';

import '../../../../core/database/app_database.dart';
import '../../../../core/database/stock_quantity.dart';
import '../../../../core/l10n/app_locale_state.dart';
import '../../../../core/quantity/quantity.dart';
import '../../../auth/domain/models/app_capability.dart';
import '../../../commercial/domain/feature_access.dart';
import '../models/roll.dart';

export '../models/roll.dart';

part 'roll_posting.dart';

const _profiles = 'fabric_profiles';
const _rolls = 'fabric_rolls';
const _events = 'roll_movements';
const _feature = ValueFeature.verticalTools;
const _manage = AppCapability.manageInventory;
const _sell = AppCapability.createSale;
const _uuid = Uuid();

bool _metres(String symbol, String name) =>
    const {'م', 'm'}.contains(symbol.trim().toLowerCase()) ||
    const {'متر', 'meter', 'metre'}.contains(name.trim().toLowerCase());

class RollAllocation {
  RollAllocation(this.scope);
  final CommercialScope scope;
  AppDatabase get _db => scope.db;

  Future<List<({String productId, String name})>> catalog() =>
      _db.transaction(() async {
        await scope.require(_feature, _manage);
        final units =
            await (_db.select(_db.units)..where(
                  (u) =>
                      u.merchantId.equals(scope.merchantId) &
                      u.branchId.equals(scope.branchId),
                ))
                .get();
        final ids = units
            .where((u) => _metres(u.symbol, u.name))
            .map((u) => u.id);
        final products =
            await (_db.select(_db.products)
                  ..where(
                    (p) =>
                        p.merchantId.equals(scope.merchantId) &
                        p.branchId.equals(scope.branchId) &
                        p.isActive &
                        p.trackStock &
                        p.baseUnitId.isIn(ids),
                  )
                  ..orderBy([(p) => OrderingTerm.asc(p.name)]))
                .get();
        await scope.require(_feature, _manage);
        return [for (final p in products) (productId: p.id, name: p.name)];
      });

  Future<RollPosition> position(String id) => _db.transaction(() async {
    await scope.require(_feature, _manage);
    return _position(await _stock(id));
  });

  Future<bool> enrolled(String id) async {
    await scope.require(_feature, _sell);
    return await scope.read(_profiles, id) != null;
  }

  Future<StockQuantity> _stock(String productId) => StockQuantity.read(
    _db,
    merchantId: scope.merchantId,
    branchId: scope.branchId,
    productId: productId,
  );

  Future<RollPosition?> forSale(String productId) => _db.transaction(() async {
    await scope.require(_feature, _sell);
    if (await scope.read(_profiles, productId) == null) {
      return null;
    }
    return _position(await _stock(productId));
  });

  Future<List<Map<String, dynamic>>> _records(
    String kind,
    String productId,
  ) async {
    final rows = await _db
        .customSelect(
          "SELECT payload FROM commercial_records WHERE merchant_id = ? AND branch_id = ? AND kind = ? AND json_extract(payload, '\$.product_id') = ? ORDER BY updated_at, id",
          variables: [
            Variable(scope.merchantId),
            Variable(scope.branchId),
            Variable(kind),
            Variable(productId),
          ],
        )
        .get();
    return [
      for (final row in rows)
        jsonDecode(row.read<String>('payload')) as Map<String, dynamic>,
    ];
  }

  // Counting nonzero postings also detects an uncounted receipt and withdrawal
  // of equal size, even if they leave the same aggregate balance.
  Future<int> _movementCount(String id) async {
    final m = _db.stockMovements;
    final count = m.id.count();
    final row =
        await (_db.selectOnly(m)
              ..addColumns([count])
              ..where(
                m.merchantId.equals(scope.merchantId) &
                    m.branchId.equals(scope.branchId) &
                    m.productId.equals(id) &
                    m.quantityValue.equals(BigInt.zero).not(),
              ))
            .getSingle();
    return row.read(count)!;
  }

  Future<RollPosition> _position(StockQuantity stock) async {
    final p = stock.product;
    if (!p.trackStock ||
        !p.isActive ||
        !_metres(stock.unit.symbol, stock.unit.name)) {
      throw StateError('Inactive or non-metre stock');
    }
    final profile = await scope.read(_profiles, p.id);
    final rolls = [
      for (final row in await _records(_rolls, p.id))
        if ((row['remaining_raw'] as int) > 0) Roll.fromJson(row),
    ];
    final count = await _movementCount(p.id);
    final total = rolls.fold(
      BigInt.zero,
      (n, r) => n + BigInt.from(r.remainingRaw),
    );
    return RollPosition(
      productId: p.id,
      name: p.name,
      scale: stock.onHand.scale,
      onHandRaw: stock.onHand.rawValue,
      thresholdRaw: profile?['threshold_raw'] as int? ?? 0,
      revision: profile?['revision'] as int? ?? 0,
      movementCount: count,
      rolls: List.unmodifiable(rolls),
      balanced:
          profile != null &&
          profile['unit_id'] == stock.unit.id &&
          profile['scale'] == stock.onHand.scale &&
          profile['movements'] == count &&
          total == BigInt.from(stock.onHand.rawValue),
    );
  }

  Future<void> _event(
    String productId,
    String kind,
    Map<String, dynamic> values, {
    String? id,
  }) async {
    final key = id ?? _uuid.v4();
    if (await scope.read(_events, key) != null) {
      throw StateError('Duplicate roll movement');
    }
    await scope.put(_events, key, {
      'kind': kind,
      'product_id': productId,
      'actor_id': scope.userId,
      'at': DateTime.now().toUtc().toIso8601String(),
      ...values,
    });
  }

  Future<void> reconcile(
    RollPosition snapshot,
    List<Roll> counted, {
    required int thresholdRaw,
  }) {
    final input = List<Roll>.unmodifiable(counted);
    return _db.transaction(() async {
      await scope.require(_feature, _manage);
      final productId = snapshot.productId;
      final stock = await StockQuantity.load(
        _db,
        merchantId: scope.merchantId,
        branchId: scope.branchId,
        productId: productId,
      );
      final fresh = await _position(stock);
      if (fresh.revision != snapshot.revision ||
          fresh.movementCount != snapshot.movementCount ||
          fresh.onHandRaw != snapshot.onHandRaw ||
          fresh.scale != snapshot.scale) {
        throw StateError('Refresh the roll count');
      }
      if (thresholdRaw < 0 ||
          input.fold(BigInt.zero, (n, r) => n + BigInt.from(r.remainingRaw)) !=
              BigInt.from(fresh.onHandRaw)) {
        throw StateError('Roll count must match stock');
      }
      final old = {for (final r in fresh.rolls) r.id: r};
      final used = {
        for (final r in await scope.rows(_rolls))
          if (r['product_id'] != productId || r['remaining_raw'] == 0)
            (r['barcode'] as String).toLowerCase(),
      };
      final revision = fresh.revision + 1;
      Future<void> save(Roll roll, Roll? before, int raw) async {
        final id = before?.id ?? _uuid.v4();
        final data = {
          ...roll.toJson(),
          'id': id,
          'product_id': productId,
          'remaining_raw': raw,
          'original_raw': before?.originalRaw ?? raw,
          'version': (before?.version ?? 0) + 1,
          'remnant': before?.remnant ?? false,
        };
        await scope.put(_rolls, id, data);
        await _event(productId, 'count', {
          'roll_id': id,
          'barcode': data['barcode'],
          'delta_raw': raw - (before?.remainingRaw ?? 0),
          'after': data,
          'revision': revision,
          'threshold_raw': thresholdRaw,
        });
      }

      for (final r in input) {
        final before = old.remove(r.id);
        if ((r.id.isNotEmpty &&
                (before == null ||
                    before.version != r.version ||
                    r.remainingRaw > before.originalRaw)) ||
            r.remainingRaw <= 0 ||
            r.widthMm <= 0 ||
            [
              r.barcode,
              r.shade,
              r.source,
              r.location,
              r.color,
            ].any((v) => v.trim().isEmpty || v.length > 256) ||
            !used.add(r.barcode.trim().toLowerCase())) {
          throw ArgumentError('Invalid roll, length or duplicate barcode');
        }
        await save(r, before, r.remainingRaw);
      }
      for (final removed in old.values) {
        await save(removed, removed, 0);
      }
      await scope.require(_feature, _manage);
      await scope.put(_profiles, productId, {
        'product_id': productId,
        'revision': revision,
        'unit_id': stock.unit.id,
        'scale': fresh.scale,
        'threshold_raw': thresholdRaw,
        'movements': fresh.movementCount,
      });
    });
  }

  Future<void> reject(
    String productId,
    Quantity length,
    CutConstraints constraints,
  ) => _db.transaction(() async {
    final p = await forSale(productId);
    if (p == null ||
        !p.balanced ||
        constraints.thresholdRaw != p.thresholdRaw ||
        constraints.barcode != null) {
      throw StateError('Refresh rolls');
    }
    final base = length.rescaleExact(p.scale);
    final proposal = proposeCut(base, p.rolls, constraints);
    if (proposal.canCut || proposal.longestRaw == 0) {
      throw StateError('No continuous length rejection');
    }
    await _event(productId, 'rejected', {
      'length_raw': base.rawValue,
      'longest_raw': proposal.longestRaw,
      'width_mm': constraints.widthMm,
      'color': constraints.color,
      'shade': constraints.shade,
    });
  });

  Future<List<Map<String, dynamic>>> movements(String productId) async {
    await scope.require(_feature, _manage);
    return _records(_events, productId);
  }

  Future<({int soldRaw, int wasteRaw, int rejected, int remnantSalesMinor})>
  metrics(String productId) async {
    final rows = await movements(productId);
    var sold = 0, waste = 0, rejected = 0, remnants = 0;
    final cancelled = {
      for (final row in rows)
        if (row['kind'] == 'cancel') row['sale_id'],
    };
    for (final r in rows) {
      if (r['kind'] == 'rejected') {
        rejected++;
      }
      if (r['kind'] == 'cut') {
        waste += r['waste_raw'] as int;
        if (!cancelled.contains(r['sale_id'])) {
          sold -= r['delta_raw'] as int;
          remnants += r['remnant_sales_minor'] as int;
        }
      }
    }
    return (
      soldRaw: sold,
      wasteRaw: waste,
      rejected: rejected,
      remnantSalesMinor: remnants,
    );
  }
}
