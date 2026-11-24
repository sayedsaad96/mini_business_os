import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mini_business_os/core/database/app_database.dart';
import 'package:mini_business_os/features/reports/data/repositories/report_repository_impl.dart';

void main() {
  test(
    'a 100,000 invoice period preserves exact totals and branch scope',
    () async {
      final db = AppDatabase.forTesting(NativeDatabase.memory());
      addTearDown(db.close);
      final reports = ReportRepositoryImpl(db);
      final start = DateTime.utc(2026, 1, 10);
      final end = DateTime.utc(2026, 1, 11);

      await db.transaction(() async {
        await db
            .into(db.merchants)
            .insert(
              MerchantsCompanion.insert(
                id: 'scale',
                merchantCode: 'SCALE',
                businessName: 'Synthetic',
                businessPreset: 'general_trade',
              ),
            );
        for (final branch in ['a', 'b']) {
          await db
              .into(db.branches)
              .insert(
                BranchesCompanion.insert(
                  id: branch,
                  merchantId: 'scale',
                  branchCode: branch,
                  name: branch,
                ),
              );
          await db
              .into(db.units)
              .insert(
                UnitsCompanion.insert(
                  id: 'unit-$branch',
                  merchantId: 'scale',
                  branchId: Value(branch),
                  name: 'Piece',
                  symbol: 'pc',
                ),
              );
          await db
              .into(db.products)
              .insert(
                ProductsCompanion.insert(
                  id: 'product-$branch',
                  merchantId: 'scale',
                  branchId: Value(branch),
                  name: 'Item',
                  baseUnitId: 'unit-$branch',
                  defaultSellingPrice: 337,
                  purchaseCost: 11,
                ),
              );
          await db
              .into(db.customers)
              .insert(
                CustomersCompanion.insert(
                  id: 'customer-$branch',
                  merchantId: 'scale',
                  branchId: Value(branch),
                  name: 'Customer',
                ),
              );
          await db
              .into(db.moneyAccounts)
              .insert(
                MoneyAccountsCompanion.insert(
                  id: 'account-$branch',
                  merchantId: 'scale',
                  branchId: Value(branch),
                  name: 'Drawer',
                  type: 'cash',
                ),
              );
        }
        await db.customStatement(
          '''
        WITH RECURSIVE ids(n) AS (
          VALUES(1) UNION ALL SELECT n + 1 FROM ids WHERE n < 100000
        )
        INSERT INTO sales(
          id, merchant_id, branch_id, invoice_number, customer_id,
          subtotal, discount_amount, tax_amount, total_amount, created_at
        )
        SELECT 'sale-' || n, 'scale', CASE n % 2 WHEN 0 THEN 'a' ELSE 'b' END,
          'INV-' || n, CASE n % 2 WHEN 0 THEN 'customer-a' ELSE 'customer-b' END,
          310, 10, 37, 337, ? FROM ids
      ''',
          [start.add(const Duration(hours: 12)).millisecondsSinceEpoch ~/ 1000],
        );
        await db.customStatement('''
        INSERT INTO sale_items(
          id, sale_id, product_id, product_name, unit_id, unit_name,
          quantity_value, quantity_scale, issued_inventory_value,
          unit_price, total_price, line_net_amount
        )
        SELECT id || '-line', id, 'product-' || branch_id, 'Item', 'unit-' || branch_id,
          'piece', 1, 1, 1125, 337, 337, 300
        FROM sales
      ''');
        await db.customStatement('''
        INSERT INTO payments(
          id, merchant_id, branch_id, sale_id, money_account_id,
          amount, payment_method, created_at
        )
        SELECT id || '-payment', merchant_id, branch_id, id, 'account-' || branch_id,
          337, CASE branch_id WHEN 'a' THEN 'cash' ELSE 'card' END, created_at
        FROM sales
      ''');
      });

      final sales = await reports.getSalesReport(
        merchantId: 'scale',
        startDate: start,
        endDate: end,
      );
      expect(sales.invoicesCount, 100000);
      expect(sales.netSales.minorUnits, 30000000);
      expect(sales.netTax.minorUnits, 3700000);
      expect(sales.totalDiscounts.minorUnits, 1000000);
      expect(sales.paymentBreakdown['cash']!.minorUnits, 16850000);
      expect(sales.paymentBreakdown['card']!.minorUnits, 16850000);
      expect(sales.topProducts.map((row) => row.totalRevenue.minorUnits), [
        15000000,
        15000000,
      ]);

      final profit = await reports.getProfitLossReport(
        merchantId: 'scale',
        branchId: 'a',
        startDate: start,
        endDate: end,
      );
      expect(profit.netSalesRevenue.minorUnits, 15000000);
      expect(profit.netTax.minorUnits, 1850000);
      expect(profit.costOfGoodsSold.minorUnits, 562500);
      final closing = await reports.getDailyClosingSummary(
        merchantId: 'scale',
        date: start,
      );
      expect(closing.salesCount, 100000);
      expect(closing.netSales.minorUnits, 30000000);
      expect(closing.estimatedCostOfGoods.minorUnits, 1125000);
    },
  );
}
