import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mini_business_os/core/database/app_database.dart';
import 'package:mini_business_os/features/commercial/domain/feature_access.dart';
import 'package:mini_business_os/features/products/domain/services/replacement_pricing.dart';
import 'package:mini_business_os/features/purchases/domain/services/purchase_planner.dart';

void main() {
  test(
    'rounds 20 missing units to 24 and respects available cash and minimum',
    () {
      const budget = PlanBudget(2000000, reserve: 300000);
      expect(budget.free, 1700000);
      const input = OrderRules(incoming: 3, lead: 3, safety: 1, review: 3);
      final need = input.shortage(sold: 112000000, days: 28, stock: 5000000);
      expect(need, 20);
      expect(input.units(need, 6, 60000, budget.free), 24);
      expect(input.units(need, 6, 60000, 119999), 6);
      expect(const OrderRules(minimum: 12).units(need, 6, 60000, 119999), 0);
      expect(const PlanBudget(100, reserve: 60, obligations: 50).free, 0);
      expect(
        () => const PlanBudget(100, reserve: -1).free,
        throwsArgumentError,
      );
      expect(input.shortage(sold: 112000000, days: 28, stock: 5250000), 20);
    },
  );
  test('saved basket is bound to quote and stock and does not post', () async {
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    addTearDown(db.close);
    final scope = CommercialScope.forTesting(db, 'm', 'b', 'owner');
    await db.customStatement(
      "INSERT INTO merchants(id,merchant_code,business_name,business_preset) VALUES ('m','M','Shop','general_trade')",
    );
    await db.customStatement(
      "INSERT INTO branches(id,merchant_id,branch_code,name) VALUES ('b','m','B','Main')",
    );
    await db.customStatement(
      "INSERT INTO units(id,merchant_id,branch_id,name,symbol,scale) VALUES ('u','m','b','Piece','pc',1)",
    );
    await db.customStatement(
      "INSERT INTO products(id,merchant_id,branch_id,name,base_unit_id,default_selling_price,purchase_cost) VALUES ('p','m','b','Item','u',15000,10000)",
    );
    await db.customStatement(
      "INSERT INTO suppliers(id,merchant_id,branch_id,name) VALUES ('s','m','b','Supplier')",
    );
    await db.customStatement(
      "INSERT INTO stock_levels(id,merchant_id,branch_id,product_id,current_quantity_value) VALUES ('l','m','b','p',5)",
    );
    final now = DateTime.now().toUtc();
    Future<void> quote(int cost) => ReplacementPricing(scope).saveQuote(
      ReplacementQuote.manual(
        id: 'q',
        productId: 'p',
        supplierId: 's',
        packPriceMinor: cost,
        packSize: 6,
        observedAt: now.subtract(const Duration(days: 1)),
        expiresAt: now.add(const Duration(days: 1)),
        currency: 'EGP',
      ),
    );
    await quote(60000);
    final planner = PurchasePlanner(scope);
    const budget = PlanBudget(2000000, reserve: 300000);
    const settings = {'p': OrderRules(trial: 28, incoming: 3)};
    final preview = await planner.calculate(budget, settings);
    expect(preview.total, 240000);
    final id = await planner.save(preview);
    expect(await planner.save(preview), id);
    await scope.put('stock_exclusions', 'p', {
      'pause_until': now.add(const Duration(days: 2)).toIso8601String(),
    });
    final paused = await planner.calculate(budget, settings);
    expect(paused.lines.single.paused, isTrue);
    expect(paused.total, 0);
    await expectLater(planner.approve(id), throwsStateError);
    await scope.put('stock_exclusions', 'p', {
      'pause_until': now.subtract(const Duration(days: 2)).toIso8601String(),
    });
    expect((await planner.calculate(budget, settings)).total, 240000);
    await quote(61000);
    await expectLater(planner.approve(id), throwsStateError);
    final next = await planner.calculate(budget, settings);
    final id2 = await planner.save(next);
    await db.customStatement(
      "UPDATE stock_levels SET current_quantity_value=6",
    );
    await expectLater(planner.approve(id2), throwsStateError);
    final id3 = await planner.save(await planner.calculate(budget, settings));
    await planner.approve(id3);
    await planner.approve(id3);
    await db.customStatement(
      "INSERT INTO customers(id,merchant_id,branch_id,name) VALUES ('c','m','b','Walk in')",
    );
    await db.customStatement(
      "INSERT INTO sales(id,merchant_id,branch_id,invoice_number,customer_id,subtotal,total_amount) VALUES ('sale','m','b','INV','c',1170000,1170000)",
    );
    await db.customStatement(
      "INSERT INTO sale_items(id,sale_id,product_id,product_name,unit_id,unit_name,quantity_value,quantity_scale,base_unit_multiplier,unit_price,total_price) VALUES ('i','sale','p','Item','u','Box',10000,1000,12,117000,1170000)",
    );
    await db.customStatement(
      "INSERT INTO returns(id,merchant_id,branch_id,return_number,return_type,subtotal,total_amount,refund_method) VALUES ('r','m','b','RET','sale_return',78000,78000,'cash')",
    );
    await db.customStatement(
      "INSERT INTO return_items(id,return_id,product_id,product_name,quantity,quantity_scale,unit_cost,unit_price,total_amount) VALUES ('ri','r','p','Item',8,1,5000,9750,78000)",
    );
    final decision = (await planner.calculate(budget, {
      'p': const OrderRules(incoming: 2),
    })).lines.single;
    expect(decision.sold, 112000000);
    expect(decision.days, isNull);
    expect(decision.need, 20);
    expect(decision.units, 24);
    expect(await db.select(db.purchases).get(), isEmpty);
    expect(await db.select(db.postingReceipts).get(), isEmpty);
    expect(await db.select(db.stockMovements).get(), isEmpty);
    expect(
      (await db.select(db.stockLevels).getSingle()).currentQuantityValue,
      BigInt.from(6),
    );
  });
}
