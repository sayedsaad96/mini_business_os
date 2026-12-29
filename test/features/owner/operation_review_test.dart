import 'package:drift/native.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mini_business_os/core/database/app_database.dart';
import 'package:mini_business_os/features/commercial/domain/feature_access.dart';
import 'package:mini_business_os/features/owner/presentation/widgets/operation_review_screen.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mini_business_os/features/owner/domain/services/operation_review.dart';

void main() {
  ShiftFacts facts(int index, int invoices, int returns) {
    final start = DateTime.utc(2025, 1, 1).add(Duration(days: index * 7));
    return ShiftFacts(
      id: '$index',
      start: start,
      end: start.add(const Duration(hours: 8)),
      invoices: invoices,
      returns: returns,
      returnIds: List.generate(returns, (i) => '$index-$i'),
      variance: 0,
      valid: true,
    );
  }

  test('return comparison requires both thresholds and is deterministic', () {
    final history = List.generate(10, (i) => facts(i, 100, 3));
    final current = facts(11, 100, 12);
    final first = evaluateShift(current, history, branchId: 'b');
    expect(
      first.where((a) => a.rule == 'returns' && !a.insufficient),
      hasLength(1),
    );
    expect(
      evaluateShift(current, history, branchId: 'b').single.id,
      first.single.id,
    );
    expect(evaluateShift(facts(11, 500, 12), history, branchId: 'b'), isEmpty);
  });
  test('insufficient history and small current sample are explicit', () {
    expect(
      evaluateShift(facts(11, 100, 12), [], branchId: 'b').single.insufficient,
      isTrue,
    );
    expect(
      evaluateShift(
        facts(11, 29, 12),
        List.generate(10, (i) => facts(i, 100, 3)),
        branchId: 'b',
      ).single.insufficient,
      isTrue,
    );
  });

  Future<AppDatabase> fixture() async {
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    addTearDown(db.close);
    await db.customStatement('PRAGMA foreign_keys=OFF');
    await db.customStatement(
      "INSERT INTO merchants(id,merchant_code,business_name,business_preset) VALUES('m','M','Shop','general_trade')",
    );
    await db.customStatement(
      "INSERT INTO branches(id,merchant_id,branch_code,name) VALUES('b','m','B','Main')",
    );
    for (var i = 0; i <= 10; i++) {
      final at =
          DateTime.utc(
            2025,
            1,
            1,
            8,
          ).add(Duration(days: 7 * i)).millisecondsSinceEpoch ~/
          1000;
      await db.customStatement(
        "INSERT INTO cash_shifts(id,merchant_id,branch_id,shift_number,opened_at,opening_cash,closed_at,variance,status) VALUES(?,'m','b',?,?,0,?,-500,'closed')",
        ['shift$i', i, at, at + 28800],
      );
      await db.customStatement(
        """WITH RECURSIVE n(x) AS (SELECT 1 UNION ALL SELECT x+1 FROM n WHERE x<100)
        INSERT INTO sales(id,merchant_id,branch_id,invoice_number,customer_id,subtotal,total_amount,created_at,cashier_id,discount_amount)
        SELECT 's$i-'||x,'m','b','INV-$i-'||x,'c',50000,50000,?,'clerk',CASE WHEN $i=10 AND x<=2 THEN 800 ELSE 0 END FROM n""",
        [at + 60],
      );
      await db.customStatement(
        """WITH RECURSIVE n(x) AS (SELECT 1 UNION ALL SELECT x+1 FROM n WHERE x<?)
        INSERT INTO returns(id,merchant_id,branch_id,return_number,return_type,subtotal,total_amount,refund_method,created_at)
        SELECT 'r$i-'||x,'m','b','RET-$i-'||x,'sale_return',200,200,'cash',? FROM n""",
        [i == 10 ? 12 : 3, at + 120],
      );
      if (i == 10) {
        await db.customStatement(
          "INSERT INTO sale_items(id,sale_id,product_id,product_name,unit_id,unit_name,quantity_value,quantity_scale,unit_price,total_price,line_net_amount,issued_inventory_value) VALUES('line','s10-1','a','a','u','pc',1,1,50000,50000,50000,6000000)",
        );
        await db.customStatement(
          "INSERT INTO sales(id,merchant_id,branch_id,invoice_number,customer_id,subtotal,total_amount,created_at,cancelled_at,status) VALUES('void','m','b','VOID','c',400,400,?,?,'cancelled')",
          [at, at + 300],
        );
        await db.customStatement(
          "INSERT INTO money_account_movements(id,merchant_id,branch_id,account_id,transaction_id,kind,signed_amount,currency,effective_at) VALUES('paid','m','b','bank','void','sale',400,'EGP',?)",
          [at + 30],
        );
        await db.customStatement(
          "INSERT INTO stock_movements(id,merchant_id,branch_id,product_id,movement_type,quantity_value,quantity_scale,cost_price,created_at) VALUES('change','m','b','a','adjustment_out',-10,1,5000,?)",
          [at + 300],
        );
      }
    }
    return db;
  }

  test('all seven rules use branch evidence and retain decisions without modifying sales', () async {
    final db = await fixture();
    final scope = CommercialScope.forTesting(db, 'm', 'b', 'owner');
    final s = OperationReviewService(scope);
    for (final key in ['variance', 'discount', 'adjustment']) {
      await s.setRule(
        key,
        enabled: true,
        threshold: key == 'adjustment' ? 1 : 500,
      );
    }
    await s.setRule('outside_hours', enabled: true, startHour: 13, endHour: 20);
    final preview = await s.load(persist: false);
    expect(
      preview.where((r) => r.shiftId == 'shift10').map((r) => r.rule),
      unorderedEquals(reviewRuleKeys),
    );
    expect(await scope.rows('operation_reviews'), isEmpty);
    final alerts = await s.load();
    final item = alerts.singleWhere((r) => r.rule == 'returns');
    expect(item.numerator, 12);
    expect(item.denominator, 100);
    expect(item.baselineNumerator, 30);
    expect(await s.documents(item.id), hasLength(12));
    await s.load();
    expect(await scope.rows('operation_reviews'), hasLength(alerts.length));
    await s.decide(item.id, 'justified', 'حملة استبدال', expectedVersion: 0);
    await expectLater(
      s.decide(item.id, 'needs_action', 'stale', expectedVersion: 0),
      throwsStateError,
    );
    expect(
      (await s.load()).singleWhere((r) => r.rule == 'returns').isOpen,
      isFalse,
    );
    await s.setRule('returns', enabled: false);
    final archived = (await s.load()).singleWhere((r) => r.rule == 'returns');
    expect(archived.archived, isTrue);
    expect(archived.history.single['by'], 'owner');
    expect(await db.select(db.sales).get(), hasLength(1101));
    expect(await db.select(db.approvalRequests).get(), isEmpty);
    expect(await db.select(db.moneyAccountMovements).get(), hasLength(1));
    final other = OperationReviewService(
      CommercialScope.forTesting(db, 'm', 'other', 'owner'),
    );
    await expectLater(other.documents(item.id), throwsStateError);
  });
  test('untrusted sync metadata prevents owner alerts', () async {
    final db = await fixture();
    await db.customStatement(
      "INSERT INTO sync_meta(key,value,updated_at) VALUES('device_status','{}',unixepoch())",
    );
    final service = OperationReviewService(
      CommercialScope.forTesting(db, 'm', 'b', 'owner'),
    );
    final alerts = await service.load();
    expect(alerts.single.insufficient, isTrue);
    expect(alerts.single.isOpen, isFalse);
  });
  testWidgets('owner can inspect evidence at 320 pixels', (tester) async {
    final db = await fixture();
    await tester.binding.setSurfaceSize(const Size(320, 640));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final scope = CommercialScope.forTesting(db, 'm', 'b', 'owner');
    await tester.pumpWidget(
      MaterialApp(home: OperationReviewScreen(scope: scope)),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('نسبة المرتجعات'));
    await tester.pumpAndSettle();
    await tester.drag(find.byType(ListView), const Offset(0, -290));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('افتح المستندات المؤيدة'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('افتح المستندات المؤيدة'));
    await tester.pumpAndSettle();
    expect(find.text('RET-10-1'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
