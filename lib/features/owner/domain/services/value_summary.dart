import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:drift/drift.dart';

import '../../../../core/time/business_time_zone.dart';
import '../../../auth/domain/models/app_capability.dart';
import '../../../commercial/domain/feature_access.dart';
import '../../../commercial/domain/linked_sales.dart';
import '../../../inventory/domain/services/slow_stock.dart';

export '../../../commercial/domain/linked_sales.dart'
    show SaleEvidence, combineEvidence;

class ValueSummary {
  const ValueSummary(this.period, this.version, this.createdAt, this.data);
  final String period;
  final int version;
  final DateTime createdAt;
  final Map<String, dynamic> data;
  int get uniqueSalesMinor => data['sales'] as int;
  int get collectionsMinor => data['collections'] as int;
  int? get stockMinor => data['stock'] as int?;
  int? get estimateMinor => data['estimated_requests'] as int?;
}

class ValueSummaryService {
  const ValueSummaryService(this.scope);
  final CommercialScope scope;
  Future<void> _owner() async {
    await scope.require(
      ValueFeature.opportunities,
      AppCapability.viewOwnerControl,
    );
    await scope.require(ValueFeature.opportunities, AppCapability.viewReports);
  }

  Future<ValueSummary> summarize({DateTime? month}) async {
    await _owner();
    final db = scope.db;
    final merchant = scope.merchantId, branch = scope.branchId;
    final now = DateTime.now().toUtc();
    final zone =
        (await (db.select(db.branches)..where(
                  (b) => b.id.equals(branch) & b.merchantId.equals(merchant),
                ))
                .getSingle())
            .businessTimeZone;
    final today = BusinessTimeZone.dateAt(now, zone);
    final date = month ?? today;
    final period = DateTime.utc(date.year, date.month);
    if (period.isAfter(today)) {
      throw ArgumentError('Future month');
    }
    final start = BusinessTimeZone.startOfDay(period, zone);
    final end = BusinessTimeZone.startOfDay(
      DateTime.utc(date.year, date.month + 1),
      zone,
    );
    final key = period.toIso8601String().substring(0, 7);
    final lost = await scope.allows(
      ValueFeature.lostSales,
      AppCapability.viewReports,
    );
    final stock =
        await scope.allows(
          ValueFeature.slowStock,
          AppCapability.viewProfitReports,
        ) &&
        await scope.allows(ValueFeature.slowStock, AppCapability.viewInventory);
    if (!lost && !stock) {
      throw StateError('No authorized source');
    }
    return db.transaction(() async {
      final requested = <String, int>{};
      var estimate = BigInt.zero, unknown = 0;
      if (lost) {
        for (final row in await scope.rows('missed_sale_allocations')) {
          final id = row['sale_item_id'] as String;
          requested[id] = (requested[id] ?? 0) + (row['base_quantity'] as int);
        }
        for (final row in await scope.rows('missed_demands')) {
          final at = DateTime.parse(row['created_at'] as String);
          if (at.isBefore(start) || !at.isBefore(end) || at.isAfter(now)) {
            continue;
          }
          final price = row['price_minor'];
          if (price is int) {
            estimate +=
                BigInt.from(price) *
                BigInt.from(row['quantity'] as int) ~/
                BigInt.from(row['scale'] as int);
          } else {
            unknown++;
          }
        }
      }
      final slow = SlowStockService(scope);
      final moved = stock ? await slow.attributedUnits(now) : <String, int>{};
      final inventory = stock && !end.isBefore(now)
          ? (await slow.rank(asOf: now)).where((p) => p.isSlow).toList()
          : null;
      final result = await readLinkedSales(
        scope,
        start: start,
        end: end,
        now: now,
        requested: requested,
        moved: moved,
      );
      final totals = result.totals;
      final data = <String, dynamic>{
        'source_demand': lost,
        'source_stock': stock,
        'sales': totals.uniqueSalesMinor,
        'collections': totals.collectionsMinor,
        'invoices': totals.invoiceCount,
        'estimated_requests': lost ? estimate.toInt() : null,
        'unknown_prices': unknown,
        'stock':
            inventory == null || inventory.any((i) => i.exposureMinor == null)
            ? null
            : inventory.fold<int>(0, (n, i) => n + i.exposureMinor!),
        'estimated_stock': inventory?.any((i) => i.estimated) ?? false,
        'line_ids': result.lineIds,
      };
      await _owner();
      final fingerprint = sha256
          .convert(utf8.encode(jsonEncode(data)))
          .toString();
      final previous = await history(key);
      if (previous.isNotEmpty &&
          previous.first.data['fingerprint'] == fingerprint) {
        return previous.first;
      }
      final version = previous.isEmpty ? 1 : previous.first.version + 1;
      final saved = {...data, 'fingerprint': fingerprint};
      final sources = '${lost ? 1 : 0}${stock ? 1 : 0}';
      await scope.put('value_summaries', '$key/$sources/$version', {
        'period': key,
        'created_at': now.toIso8601String(),
        'version': version,
        'data': saved,
      });
      return ValueSummary(key, version, now, saved);
    });
  }

  Future<List<ValueSummary>> history(String period) async {
    await _owner();
    final lost = await scope.allows(
      ValueFeature.lostSales,
      AppCapability.viewReports,
    );
    final stock =
        await scope.allows(
          ValueFeature.slowStock,
          AppCapability.viewProfitReports,
        ) &&
        await scope.allows(ValueFeature.slowStock, AppCapability.viewInventory);
    final rows = await scope.rows('value_summaries');
    return [
      for (final row in rows)
        if (row['period'] == period &&
            row['data']['source_demand'] == lost &&
            row['data']['source_stock'] == stock)
          ValueSummary(
            period,
            row['version'] as int,
            DateTime.parse(row['created_at'] as String),
            row['data'] as Map<String, dynamic>,
          ),
    ]..sort((a, b) => b.version.compareTo(a.version));
  }
}
