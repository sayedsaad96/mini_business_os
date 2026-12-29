import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:uuid/uuid.dart';

import '../../../../core/database/app_database.dart';
import '../../../auth/domain/models/app_capability.dart';
import '../../../commercial/domain/feature_access.dart';

final _maxMinor = BigInt.parse('9223372036854775807');
int _ceilRatio(BigInt numerator, BigInt denominator) {
  if (numerator.isNegative || denominator <= BigInt.zero) {
    throw ArgumentError('Invalid ratio');
  }
  final result = (numerator + denominator - BigInt.one) ~/ denominator;
  if (result > _maxMinor) {
    throw ArgumentError('Amount is too large');
  }
  return result.toInt();
}

class ReplacementQuote {
  ReplacementQuote.manual({
    required this.id,
    required this.productId,
    required this.supplierId,
    required int packPriceMinor,
    required this.packSize,
    required this.observedAt,
    required this.expiresAt,
    required this.currency,
    this.source = 'manual',
    this.discountMinor = 0,
    this.freightMinor = 0,
    this.taxBasis = 'net',
  }) : unitCostMinor = _cost(
         packPriceMinor,
         packSize,
         discountMinor,
         freightMinor,
       ),
       packPriceMinor = packPriceMinor {
    if (id.isEmpty ||
        productId.isEmpty ||
        supplierId.isEmpty ||
        currency.isEmpty ||
        !expiresAt.isAfter(observedAt) ||
        taxBasis != 'net') {
      throw ArgumentError('Invalid quote');
    }
  }

  final String id, productId, supplierId, currency, source, taxBasis;
  final int unitCostMinor,
      packPriceMinor,
      packSize,
      discountMinor,
      freightMinor;
  final DateTime observedAt, expiresAt;

  static int _cost(int price, int size, int discount, int freight) {
    if (price < 0 ||
        size <= 0 ||
        discount < 0 ||
        discount > price ||
        freight < 0) {
      throw ArgumentError('Invalid quote amount or conversion');
    }
    return _ceilRatio(
      BigInt.from(price) - BigInt.from(discount) + BigInt.from(freight),
      BigInt.from(size),
    );
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'product_id': productId,
    'supplier_id': supplierId,
    'pack_price_minor': packPriceMinor,
    'pack_size': packSize,
    'discount_minor': discountMinor,
    'freight_minor': freightMinor,
    'currency': currency,
    'tax_basis': taxBasis,
    'observed_at': observedAt.toUtc().toIso8601String(),
    'expires_at': expiresAt.toUtc().toIso8601String(),
    'source': source,
  };

  factory ReplacementQuote.fromJson(Map<String, dynamic> json) =>
      ReplacementQuote.manual(
        id: json['id'] as String,
        productId: json['product_id'] as String,
        supplierId: json['supplier_id'] as String,
        packPriceMinor: json['pack_price_minor'] as int,
        packSize: json['pack_size'] as int,
        discountMinor: (json['discount_minor'] as int?) ?? 0,
        freightMinor: (json['freight_minor'] as int?) ?? 0,
        currency: json['currency'] as String,
        taxBasis: json['tax_basis'] as String,
        observedAt: DateTime.parse(json['observed_at'] as String),
        expiresAt: DateTime.parse(json['expires_at'] as String),
        source: json['source'] as String,
      );
}

class PriceAdvice {
  const PriceAdvice(this.gapMinor, this.suggestedMinor);
  final int gapMinor, suggestedMinor;
}

PriceAdvice assessPrice(
  ReplacementQuote quote,
  int netPriceMinor,
  int marginBps,
) {
  if (netPriceMinor < 0 || marginBps < 0 || marginBps >= 10000) {
    throw ArgumentError('Invalid price or margin');
  }
  return PriceAdvice(
    netPriceMinor - quote.unitCostMinor,
    _ceilRatio(
      BigInt.from(quote.unitCostMinor) * BigInt.from(10000),
      BigInt.from(10000 - marginBps),
    ),
  );
}

class PricePreview {
  const PricePreview({
    required this.productId,
    required this.name,
    required this.oldPriceMinor,
    required this.newPriceMinor,
    required this.updatedAt,
    this.quote,
    this.historicalCostMinor,
    this.taxRateBasisPoints = 0,
    this.currentNetMinor,
  });
  final String productId, name;
  final int oldPriceMinor, newPriceMinor;
  final DateTime updatedAt;
  final ReplacementQuote? quote;
  final int? historicalCostMinor;
  final int taxRateBasisPoints;
  final int? currentNetMinor;
}

class ReplacementPricing {
  ReplacementPricing(this.scope);
  final CommercialScope scope;
  final _uuid = const Uuid();

  Future<void> _readAccess() => scope.require(
    ValueFeature.replacementCost,
    AppCapability.viewProfitReports,
  );
  Future<void> _writeAccess() =>
      scope.require(ValueFeature.replacementCost, AppCapability.manageProducts);

  Future<void> saveQuote(ReplacementQuote quote) async {
    await _readAccess();
    await _writeAccess();
    final product =
        await (scope.db.select(scope.db.products)..where(
              (p) =>
                  p.id.equals(quote.productId) &
                  p.merchantId.equals(scope.merchantId) &
                  p.branchId.equals(scope.branchId),
            ))
            .getSingleOrNull();
    final supplier =
        await (scope.db.select(scope.db.suppliers)..where(
              (s) =>
                  s.id.equals(quote.supplierId) &
                  s.merchantId.equals(scope.merchantId) &
                  s.branchId.equals(scope.branchId),
            ))
            .getSingleOrNull();
    final merchant = await (scope.db.select(
      scope.db.merchants,
    )..where((m) => m.id.equals(scope.merchantId))).getSingle();
    if (product == null ||
        !product.isActive ||
        supplier == null ||
        !supplier.isActive ||
        quote.currency != merchant.currency ||
        quote.source != 'manual') {
      throw StateError('Quote does not match this branch or currency');
    }
    await scope.put('supplier_quotes', quote.id, {
      ...quote.toJson(),
      'base_unit_id': product.baseUnitId,
      'recorded_at': DateTime.now().toUtc().toIso8601String(),
    });
  }

  Future<List<ReplacementQuote>> validQuotes({DateTime? now}) async {
    await _readAccess();
    return _validQuotes(now: now);
  }

  /// A cashier receives only a review signal, never quote amounts.
  Future<bool> needsReview(Map<String, int> netBasePrices) async {
    await scope.require(ValueFeature.replacementCost, AppCapability.createSale);
    if (netBasePrices.isEmpty) {
      return false;
    }
    final quotes = await _validQuotes(onlyProducts: netBasePrices.keys.toSet());
    final latest = <String, ReplacementQuote>{};
    for (final quote in quotes) {
      if (latest[quote.productId] == null ||
          latest[quote.productId]!.observedAt.isBefore(quote.observedAt)) {
        latest[quote.productId] = quote;
      }
    }
    return netBasePrices.entries.any(
      (item) =>
          latest[item.key] != null &&
          item.value < latest[item.key]!.unitCostMinor,
    );
  }

  Future<List<ReplacementQuote>> _validQuotes({
    DateTime? now,
    Set<String>? onlyProducts,
  }) async {
    final moment = (now ?? DateTime.now()).toUtc();
    final db = scope.db;
    final merchant = await (db.select(
      db.merchants,
    )..where((m) => m.id.equals(scope.merchantId))).getSingle();
    final products =
        await (db.select(db.products)..where(
              (p) =>
                  p.merchantId.equals(scope.merchantId) &
                  p.branchId.equals(scope.branchId) &
                  (onlyProducts == null
                      ? const Constant(true)
                      : p.id.isIn(onlyProducts)) &
                  p.isActive.equals(true),
            ))
            .get();
    final suppliers =
        await (db.select(db.suppliers)..where(
              (s) =>
                  s.merchantId.equals(scope.merchantId) &
                  s.branchId.equals(scope.branchId) &
                  s.isActive.equals(true),
            ))
            .get();
    final productIds = products.map((e) => e.id).toSet();
    final baseUnits = {for (final p in products) p.id: p.baseUnitId};
    final supplierIds = suppliers.map((e) => e.id).toSet();
    final terms = await scope.rows('supplier_terms');
    int maxAge(String id) {
      for (final term in terms) {
        if (term['supplier_id'] == id &&
            term['quote_max_age_days'] is int &&
            (term['quote_max_age_days'] as int) > 0) {
          return term['quote_max_age_days'] as int;
        }
      }
      return 30;
    }

    final quotes = <ReplacementQuote>[];
    final manual = await scope.rows('supplier_quotes');
    manual.sort(
      (a, b) => ('${b['recorded_at']}').compareTo('${a['recorded_at']}'),
    );
    for (final json in manual) {
      try {
        final q = ReplacementQuote.fromJson(json);
        if (productIds.contains(q.productId) &&
            json['base_unit_id'] == baseUnits[q.productId] &&
            supplierIds.contains(q.supplierId) &&
            q.currency == merchant.currency &&
            !q.observedAt.toUtc().isAfter(moment) &&
            moment.isBefore(q.expiresAt.toUtc()) &&
            moment.isBefore(
              q.observedAt.toUtc().add(Duration(days: maxAge(q.supplierId))),
            )) {
          quotes.add(q);
        }
      } catch (_) {
        /* Ignore malformed stored quotes. */
      }
    }
    final query =
        db.select(db.purchaseItems).join([
          innerJoin(
            db.purchases,
            db.purchases.id.equalsExp(db.purchaseItems.purchaseId),
          ),
        ])..where(
          db.purchases.merchantId.equals(scope.merchantId) &
              db.purchases.branchId.equals(scope.branchId) &
              (onlyProducts == null
                  ? const Constant(true)
                  : db.purchaseItems.productId.isIn(onlyProducts)) &
              db.purchases.status.equals('received'),
        );
    final latest = <String, ReplacementQuote>{};
    for (final row in await query.get()) {
      final purchase = row.readTable(db.purchases),
          item = row.readTable(db.purchaseItems);
      if (!productIds.contains(item.productId) ||
          !supplierIds.contains(purchase.supplierId) ||
          purchase.createdAt.toUtc().isAfter(moment) ||
          item.quantityValue <= 0 ||
          item.quantityScale <= 0 ||
          item.baseUnitMultiplier <= 0) {
        continue;
      }
      final expires = purchase.createdAt.toUtc().add(
        Duration(days: maxAge(purchase.supplierId)),
      );
      if (!moment.isBefore(expires)) {
        continue;
      }
      // Use the recorded net line amount, including allocated invoice discount; never inventory average cost.
      final net =
          item.lineNetAmount ??
          (item.taxMode == null ||
                  item.taxMode == 'exempt' ||
                  item.taxMode == 'exclusive'
              ? item.totalCost - (item.invoiceDiscountShare ?? 0)
              : null);
      if (net == null || net < 0) {
        continue;
      }
      final cost = _ceilRatio(
        BigInt.from(net) * BigInt.from(item.quantityScale),
        BigInt.from(item.quantityValue) * BigInt.from(item.baseUnitMultiplier),
      );
      final packPrice =
          BigInt.from(cost) * BigInt.from(item.baseUnitMultiplier);
      if (packPrice > _maxMinor) {
        continue;
      }
      final quote = ReplacementQuote.manual(
        id: 'purchase:${item.id}',
        productId: item.productId,
        supplierId: purchase.supplierId,
        packPriceMinor: packPrice.toInt(),
        packSize: item.baseUnitMultiplier,
        observedAt: purchase.createdAt,
        expiresAt: expires,
        currency: merchant.currency,
        source: 'purchase',
      );
      final key = '${item.productId}\u0000${purchase.supplierId}';
      if (latest[key] == null ||
          latest[key]!.observedAt.isBefore(quote.observedAt)) {
        latest[key] = quote;
      }
    }
    quotes.addAll(latest.values);
    return quotes;
  }

  Future<List<PricePreview>> preview(int marginBps) async {
    await _writeAccess();
    final quotes = await validQuotes();
    final latest = <String, ReplacementQuote>{};
    for (final q in quotes) {
      if (latest[q.productId] == null ||
          latest[q.productId]!.observedAt.isBefore(q.observedAt)) {
        latest[q.productId] = q;
      }
    }
    final products =
        await (scope.db.select(scope.db.products)..where(
              (p) =>
                  p.merchantId.equals(scope.merchantId) &
                  p.branchId.equals(scope.branchId) &
                  p.isActive.equals(true),
            ))
            .get();
    final settings = await (scope.db.select(
      scope.db.merchantSettings,
    )..where((s) => s.merchantId.equals(scope.merchantId))).getSingleOrNull();
    return [
      for (final p in products)
        if (latest[p.id] case final q?)
          () {
            final rate =
                settings != null &&
                    settings.taxesEnabled &&
                    settings.pricesIncludeTax &&
                    p.isTaxable
                ? settings.defaultTaxRateBasisPoints
                : 0;
            if (rate < 0 || rate > 10000) {
              throw StateError('Invalid tax rate');
            }
            final gross = BigInt.from(p.defaultSellingPrice);
            final denominator = BigInt.from(10000 + rate);
            final tax =
                (gross * BigInt.from(rate) + denominator ~/ BigInt.two) ~/
                denominator;
            final advice = assessPrice(q, (gross - tax).toInt(), marginBps);
            final proposed = _ceilRatio(
              BigInt.from(advice.suggestedMinor) * denominator,
              BigInt.from(10000),
            );
            return PricePreview(
              productId: p.id,
              name: p.name,
              oldPriceMinor: p.defaultSellingPrice,
              newPriceMinor: proposed,
              updatedAt: p.updatedAt,
              quote: q,
              historicalCostMinor: p.purchaseCost,
              taxRateBasisPoints: rate,
              currentNetMinor: (gross - tax).toInt(),
            );
          }(),
    ];
  }

  Future<bool> approve(PricePreview preview, {String? undoOf}) async {
    await _readAccess();
    await _writeAccess();
    if (preview.newPriceMinor < 0) {
      throw ArgumentError('Invalid price');
    }
    return scope.db.transaction(() async {
      await _writeAccess();
      if (undoOf == null) {
        final quote = preview.quote;
        if (quote == null || quote.productId != preview.productId) {
          return false;
        }
        final current = await _validQuotes();
        ReplacementQuote? latest;
        for (final q in current.where((q) => q.productId == quote.productId)) {
          if (latest == null || q.observedAt.isAfter(latest.observedAt)) {
            latest = q;
          }
        }
        if (latest == null ||
            jsonEncode(latest.toJson()) != jsonEncode(quote.toJson())) {
          return false;
        }
      }
      final db = scope.db;
      final currentProduct =
          await (db.select(db.products)..where(
                (p) =>
                    p.id.equals(preview.productId) &
                    p.merchantId.equals(scope.merchantId) &
                    p.branchId.equals(scope.branchId),
              ))
              .getSingleOrNull();
      if (currentProduct == null ||
          !currentProduct.isActive ||
          (currentProduct.minSellingPrice != null &&
              preview.newPriceMinor < currentProduct.minSellingPrice!)) {
        return false;
      }
      if (undoOf == null) {
        final settings =
            await (db.select(db.merchantSettings)
                  ..where((s) => s.merchantId.equals(scope.merchantId)))
                .getSingleOrNull();
        final rate =
            settings != null &&
                settings.taxesEnabled &&
                settings.pricesIncludeTax &&
                currentProduct.isTaxable
            ? settings.defaultTaxRateBasisPoints
            : 0;
        if (rate != preview.taxRateBasisPoints) {
          return false;
        }
      }
      final now = DateTime.now().toUtc();
      final nextVersion = preview.updatedAt.toUtc().add(
        const Duration(seconds: 1),
      );
      final count =
          await (db.update(db.products)..where(
                (p) =>
                    p.id.equals(preview.productId) &
                    p.merchantId.equals(scope.merchantId) &
                    p.branchId.equals(scope.branchId) &
                    p.name.equals(preview.name) &
                    p.defaultSellingPrice.equals(preview.oldPriceMinor) &
                    p.updatedAt.equals(preview.updatedAt),
              ))
              .write(
                ProductsCompanion(
                  defaultSellingPrice: Value(preview.newPriceMinor),
                  updatedAt: Value(
                    now.isAfter(nextVersion) ? now : nextVersion,
                  ),
                ),
              );
      if (count != 1) {
        return false;
      }
      final id = _uuid.v4();
      final record = {
        'product_id': preview.productId,
        'product_name': preview.name,
        'quote_id': ?preview.quote?.id,
        'product_version':
            (now.isAfter(nextVersion) ? now : nextVersion)
                .millisecondsSinceEpoch ~/
            1000,
        'old_price_minor': preview.oldPriceMinor,
        'new_price_minor': preview.newPriceMinor,
        'user_id': scope.userId,
        'created_at': DateTime.now().toUtc().toIso8601String(),
        'undo_of': ?undoOf,
      };
      await scope.put('price_changes', id, record);
      await db
          .into(db.auditLogs)
          .insert(
            AuditLogsCompanion.insert(
              id: _uuid.v4(),
              merchantId: scope.merchantId,
              branchId: Value(scope.branchId),
              userId: Value(scope.userId),
              action: 'replacement_price_changed',
              entityType: 'product',
              entityId: preview.productId,
              detailsJson: Value(jsonEncode(record)),
            ),
          );
      return true;
    });
  }

  Future<bool> undo(String changeId) async {
    await _readAccess();
    await _writeAccess();
    final change = await scope.read('price_changes', changeId);
    if (change == null || change['undo_of'] != null) {
      throw StateError('Change unavailable');
    }
    if ((await scope.rows('price_changes'))
        .any((c) => c['undo_of'] == changeId)) {
      return false;
    }
    final p =
        await (scope.db.select(scope.db.products)..where(
              (p) =>
                  p.id.equals(change['product_id'] as String) &
                  p.merchantId.equals(scope.merchantId) &
                  p.branchId.equals(scope.branchId),
            ))
            .getSingleOrNull();
    if (p == null ||
        p.defaultSellingPrice != change['new_price_minor'] ||
        p.updatedAt.millisecondsSinceEpoch ~/ 1000 !=
            change['product_version']) {
      return false;
    }
    return approve(
      PricePreview(
        productId: p.id,
        name: p.name,
        oldPriceMinor: p.defaultSellingPrice,
        newPriceMinor: change['old_price_minor'] as int,
        updatedAt: p.updatedAt,
      ),
      undoOf: changeId,
    );
  }
}
