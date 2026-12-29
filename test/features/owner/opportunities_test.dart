import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mini_business_os/core/database/app_database.dart';
import 'package:mini_business_os/features/owner/data/digest_metrics.dart';
import 'package:mini_business_os/features/auth/domain/models/app_capability.dart';
import 'package:mini_business_os/features/commercial/domain/feature_access.dart';
import 'package:mini_business_os/features/owner/domain/models/opportunity.dart';
import 'package:mini_business_os/features/owner/domain/services/value_summary.dart';
import 'package:mini_business_os/features/owner/domain/services/opportunity_service.dart';

void main() {
  test('one sale credited by two sources counts once, not as a collection', () {
    final result = combineEvidence(
      [
        const SaleEvidence('line', 'invoice', 50000, 1, 1),
        const SaleEvidence('line', 'invoice', 50000, 1, 1),
      ],
      {'invoice': 30000, 'unlinked': 200},
    );
    expect(result.uniqueSalesMinor, 50000);
    expect(result.collectionsMinor, 30000);
    expect(combineEvidence([], {'invoice': 30000}).collectionsMinor, 0);
  });
  test('owner grants cannot elevate staff or bypass a missing plan', () {
    expect(
      canUse(
        ValueFeature.opportunities,
        AppCapability.viewOwnerControl,
        {'opportunities'},
        staffAllowed: false,
        enabled: true,
      ),
      isFalse,
    );
    expect(
      canUse(
        ValueFeature.ownerDigest,
        AppCapability.exportReports,
        {},
        staffAllowed: true,
        enabled: true,
      ),
      isFalse,
    );
    expect(
      canUse(
        ValueFeature.slowStock,
        AppCapability.viewProfitReports,
        {'slow_stock'},
        staffAllowed: true,
        enabled: true,
      ),
      isTrue,
    );
  });
  test('review has branch history, ignores duplicate and expires when evidence changes', () async {
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    addTearDown(db.close);
    final scope = CommercialScope.forTesting(db, 'm', 'b', 'owner');
    final service = OpportunityService(scope);
    final now = DateTime.utc(2026, 12, 8);
    final item = Opportunity(
      source: ValueFeature.lostSales,
      branchId: 'b',
      period: '2026-12',
      evidence: 'a',
      count: 1,
      updatedAt: now,
      currency: 'EGP',
      kind: ValueKind.requests,
      capability: AppCapability.viewReports,
    );
    await service.mark(item, OpportunityState.reviewed);
    await service.mark(item, OpportunityState.reviewed);
    final record = (await scope.rows('opportunity_reviews')).single;
    expect(record['history'], hasLength(1));
    expect(item.statusAt(record, now), OpportunityState.reviewed);
    expect(
      item.statusAt({...record, 'evidence': 'b'}, now),
      OpportunityState.open,
    );
    expect(
      await CommercialScope.forTesting(
        db,
        'm',
        'other',
        'owner',
      ).rows('opportunity_reviews'),
      isEmpty,
    );
    expect(await db.select(db.moneyAccountMovements).get(), isEmpty);
  });

  test('monthly snapshot deduplicates invoice links and preserves corrected versions', () async {
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    addTearDown(db.close);
    final scope = CommercialScope.forTesting(db, 'm', 'b', 'owner');
    final reports = ValueSummaryService(scope);
    await db.customStatement('PRAGMA foreign_keys=OFF');
    await db.customStatement(
      "INSERT INTO merchants(id,merchant_code,business_name,business_preset) VALUES('m','M','Shop','general_trade')",
    );
    await db.customStatement(
      "INSERT INTO branches(id,merchant_id,branch_code,name) VALUES('b','m','B','Main')",
    );
    await db.customStatement(
      "INSERT INTO sales(id,merchant_id,branch_id,invoice_number,customer_id,subtotal,total_amount,created_at) VALUES('s','m','b','I','c',50000,50000,unixepoch())",
    );
    await db.customStatement(
      "INSERT INTO sale_items(id,sale_id,product_id,product_name,unit_id,unit_name,quantity_value,quantity_scale,unit_price,total_price) VALUES('i','s','a','a','u','pc',1,1,50000,50000)",
    );
    await db.customStatement(
      "INSERT INTO money_account_movements(id,merchant_id,branch_id,account_id,transaction_id,kind,signed_amount,currency,effective_at) VALUES('receipt','m','b','bank','s','sale',30000,'EGP',unixepoch())",
    );
    final stamp = DateTime.now().toUtc().toIso8601String();
    final link = {
      'sale_item_id': 'i',
      'base_quantity': 1000000,
      'linked_at': stamp,
    };
    await scope.put('missed_sale_allocations', 'a', link);
    await scope.put('stock_actions', 'p', {
      'links': [link],
      'created_at': stamp,
    });
    final first = await reports.summarize();
    expect(first.uniqueSalesMinor, 50000);
    expect(first.collectionsMinor, 30000);
    expect((await reports.summarize()).version, 1);
    await db.customStatement(
      "INSERT INTO payment_allocations(id,merchant_id,branch_id,party_type,party_id,invoice_id,payment_id,signed_amount,currency) VALUES('alloc','m','b','customer','c','s','later',10000,'EGP')",
    );
    // An allocation on its own is not a settled receipt.
    expect((await reports.summarize()).version, 1);
    await db.customStatement(
      "INSERT INTO money_account_movements(id,merchant_id,branch_id,account_id,transaction_id,kind,signed_amount,currency,effective_at) VALUES('settled','m','b','bank','later','customer_receipt',10000,'EGP',unixepoch())",
    );
    final paid = await reports.summarize();
    expect(paid.uniqueSalesMinor, 50000);
    expect(paid.collectionsMinor, 40000);
    await db.customStatement(
      "UPDATE sales SET status='cancelled' WHERE id='s'",
    );
    final corrected = await reports.summarize();
    expect(corrected.version, 3);
    expect(corrected.uniqueSalesMinor, 0);
    expect(corrected.collectionsMinor, 0);
    expect((await reports.history(first.period)).last.collectionsMinor, 30000);
    final other = ValueSummaryService(
      CommercialScope.forTesting(db, 'm', 'other', 'owner'),
    );
    expect(await other.history(first.period), isEmpty);
  });

  test(
    'a shift spanning midnight is counted on its closing day only',
    () async {
      final db = AppDatabase.forTesting(NativeDatabase.memory());
      addTearDown(db.close);
      await db.customStatement('PRAGMA foreign_keys=OFF');
      await db.customStatement(
        "INSERT INTO cash_shifts(id,merchant_id,branch_id,shift_number,opened_at,opening_cash,closed_at,variance,status) VALUES('shift','m','b',1,unixepoch('2026-12-01 21:30:00'),0,unixepoch('2026-12-01 22:05:00'),-800,'closed')",
      );
      expect(
        await settledVariance(
          db,
          'm',
          'b',
          DateTime.utc(2026, 12, 1),
          'Africa/Cairo',
        ),
        isNull,
      );
      expect(
        await settledVariance(
          db,
          'm',
          'b',
          DateTime.utc(2026, 12, 2),
          'Africa/Cairo',
        ),
        -800,
      );
    },
  );
}
