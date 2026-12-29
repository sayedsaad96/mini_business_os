import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:drift/drift.dart';

import '../../../../core/time/business_time_zone.dart';
import '../../../auth/domain/models/app_capability.dart';
import '../../../commercial/domain/feature_access.dart';
import '../../../inventory/domain/services/slow_stock.dart';
import '../../../parties/domain/services/collection_followup.dart';
import '../../../products/domain/services/replacement_pricing.dart';
import '../../../purchases/domain/services/purchase_planner.dart';
import '../../../sales/domain/services/missed_demand.dart';
import '../models/opportunity.dart';
import 'operation_review.dart';

class OpportunityService {
  const OpportunityService(this.scope);
  final CommercialScope scope;
  Future<void> _owner() async {
    await scope.require(
      ValueFeature.opportunities,
      AppCapability.viewOwnerControl,
    );
    await scope.require(ValueFeature.opportunities, AppCapability.viewReports);
  }

  Future<List<Opportunity>> load({bool forDigest = false}) async {
    if (forDigest) {
      await scope.require(
        ValueFeature.ownerDigest,
        AppCapability.viewOwnerControl,
      );
      await scope.require(ValueFeature.ownerDigest, AppCapability.viewReports);
      if (scope.isPairedOwner) {
        return [];
      }
    } else {
      await _owner();
    }
    final db = scope.db;
    final now = DateTime.now().toUtc();
    final branch =
        await (db.select(db.branches)..where(
              (b) =>
                  b.id.equals(scope.branchId) &
                  b.merchantId.equals(scope.merchantId),
            ))
            .getSingle();
    final merchant = await (db.select(
      db.merchants,
    )..where((m) => m.id.equals(scope.merchantId))).getSingle();
    final date = BusinessTimeZone.dateAt(
      now,
      branch.businessTimeZone,
    ).toIso8601String().split('T').first;
    final history = forDigest
        ? <String, Map<String, dynamic>>{}
        : {
            for (final r in await scope.rows('opportunity_reviews'))
              r['id'] as String: r,
          };
    final cards = <String, Opportunity>{};
    void add(
      ValueFeature feature,
      AppCapability cap,
      ValueKind kind,
      List<String> ids, {
      int? amount,
      bool estimated = false,
      bool urgent = false,
      bool due = false,
    }) {
      if (ids.isEmpty) {
        return;
      }
      final sorted = ids.toSet().toList()..sort();
      final item = Opportunity(
        source: feature,
        branchId: branch.id,
        period: kind == ValueKind.digest ? date : date.substring(0, 7),
        evidence: sha256
            .convert(utf8.encode(jsonEncode([sorted, amount, urgent, due])))
            .toString(),
        count: sorted.length,
        updatedAt: now,
        currency: merchant.currency,
        kind: kind,
        capability: cap,
        amountMinor: amount,
        estimated: estimated,
        urgent: urgent,
        due: due,
      );
      cards[item.key] = item.withState(item.statusAt(history[item.key], now));
    }

    if (await scope.allows(ValueFeature.lostSales, AppCapability.viewReports)) {
      final service = MissedDemandService(scope);
      final remaining = await service.remainingByDemand();
      final available = await service.availableDemandIds();
      final requests = await service.list();
      add(
        ValueFeature.lostSales,
        AppCapability.viewReports,
        ValueKind.requests,
        [
          for (final d in requests)
            if (d['status'] != 'closed' && (remaining[d['id']] ?? 0) > 0)
              '${d['id']}:${remaining[d['id']]}:${available.contains(d['id'])}',
        ],
        urgent: available.isNotEmpty,
      );
    }
    if (await scope.allows(
          ValueFeature.replacementCost,
          AppCapability.manageProducts,
        ) &&
        await scope.allows(
          ValueFeature.replacementCost,
          AppCapability.viewProfitReports,
        )) {
      final prices = await ReplacementPricing(scope).preview(0);
      add(
        ValueFeature.replacementCost,
        AppCapability.manageProducts,
        ValueKind.prices,
        [
          for (final p in prices)
            if ((p.currentNetMinor ?? p.oldPriceMinor) < p.quote!.unitCostMinor)
              '${p.productId}:${p.quote!.id}:${p.quote!.unitCostMinor}:${p.oldPriceMinor}',
        ],
        urgent: true,
      );
    }
    if (await scope.allows(
          ValueFeature.purchasePlanner,
          AppCapability.createPurchase,
        ) &&
        await scope.allows(
          ValueFeature.replacementCost,
          AppCapability.viewProfitReports,
        ) &&
        await scope.allows(ValueFeature.lostSales, AppCapability.viewReports)) {
      final drafts = (await PurchasePlanner(
        scope,
      ).drafts()).where((r) => r['approved_at'] == null).toList();
      if (drafts.isNotEmpty) {
        add(
          ValueFeature.purchasePlanner,
          AppCapability.createPurchase,
          ValueKind.draft,
          [for (final d in drafts) d['id'] as String],
          amount: drafts.last['total'] as int,
          estimated: true,
        );
      }
    }
    if (!forDigest) {
      if (await scope.allows(
            ValueFeature.collections,
            AppCapability.recordReceipt,
          ) &&
          await scope.allows(
            ValueFeature.collections,
            AppCapability.viewParties,
          )) {
        final debts = await CollectionFollowup(scope).load();
        add(
          ValueFeature.collections,
          AppCapability.viewReports,
          ValueKind.collections,
          [
            for (final d in debts)
              if (!d.disputed &&
                  !d.needsReview &&
                  d.remainingMinor > 0 &&
                  (d.missedPromise || !d.nextContact.isAfter(d.today)))
                d.revision,
          ],
          due: true,
        );
      }
      if (await scope.allows(
            ValueFeature.reviewAlerts,
            AppCapability.viewAuditLogs,
          ) &&
          await scope.allows(
            ValueFeature.reviewAlerts,
            AppCapability.viewProfitReports,
          )) {
        final alerts = await OperationReviewService(scope).load(persist: false);
        add(
          ValueFeature.reviewAlerts,
          AppCapability.viewAuditLogs,
          ValueKind.reviews,
          [
            for (final alert in alerts)
              if (alert.isOpen) '${alert.id}/${alert.status}',
          ],
          due: true,
        );
      }
      if (await scope.allows(
            ValueFeature.slowStock,
            AppCapability.viewInventory,
          ) &&
          await scope.allows(
            ValueFeature.slowStock,
            AppCapability.viewProfitReports,
          )) {
        final service = SlowStockService(scope);
        final stock = (await service.rank()).where((p) => p.isSlow).toList();
        final due = (await service.actions()).any((r) {
          final at = DateTime.tryParse('${r['review_at']}');
          return at != null && !now.isBefore(at);
        });
        add(
          ValueFeature.slowStock,
          AppCapability.viewProfitReports,
          ValueKind.stock,
          [
            for (final p in stock)
              '${p.productId}:${p.baseQuantity}:${p.bucket}',
          ],
          amount: stock.any((p) => p.exposureMinor == null)
              ? null
              : stock.fold<int>(0, (n, p) => n + p.exposureMinor!),
          estimated: stock.any((p) => p.estimated),
          due: due,
        );
      }
      if (await scope.allows(
        ValueFeature.ownerDigest,
        AppCapability.exportReports,
      )) {
        add(
          ValueFeature.ownerDigest,
          AppCapability.viewOwnerControl,
          ValueKind.digest,
          [date],
        );
      }
      await _owner();
    }
    return cards.values.toList()..sort((a, b) {
      final status = a.state.index.compareTo(b.state.index);
      final priority = a.priority.compareTo(b.priority);
      return status != 0
          ? status
          : priority != 0
          ? priority
          : a.kind.index.compareTo(b.kind.index);
    });
  }

  Future<void> mark(Opportunity item, OpportunityState state) async {
    await _owner();
    if (item.branchId != scope.branchId ||
        item.source == ValueFeature.opportunities) {
      throw StateError('Invalid opportunity');
    }
    await scope.require(item.source, item.capability);
    await scope.db.transaction(() async {
      final row = await scope.read('opportunity_reviews', item.key);
      final now = DateTime.now().toUtc();
      if (item.statusAt(row, now) == state) {
        return;
      }
      final change = {
        'state': state.name,
        'at': now.toIso8601String(),
        'user_id': scope.userId,
        'until': state == OpportunityState.snoozed
            ? now.add(const Duration(days: 1)).toIso8601String()
            : null,
        'evidence': item.evidence,
      };
      await scope.put('opportunity_reviews', item.key, {
        ...change,
        'source': item.source.key,
        'period': item.period,
        'history': [...?row?['history'] as List?, change],
      });
    });
  }
}
