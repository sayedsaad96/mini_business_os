import 'package:drift/drift.dart';
import 'package:mini_business_os/core/database/app_database.dart';

const benchmarkMerchant = 'benchmark-merchant';
const benchmarkBranch = 'benchmark-branch-0';
final benchmarkStart = DateTime.utc(2024);
final benchmarkEnd = DateTime.utc(2025);

/// Synthetic, disposable data; each branch has 5,000 products and 50,000 sales.
Future<void> seedPerformanceFixture(AppDatabase db) async {
  await db
      .into(db.merchants)
      .insert(
        MerchantsCompanion.insert(
          id: benchmarkMerchant,
          merchantCode: 'BENCH',
          businessName: 'Benchmark',
          businessPreset: 'general_retail',
        ),
      );
  for (var branch = 0; branch < 2; branch++) {
    final id = 'benchmark-branch-$branch';
    await db
        .into(db.branches)
        .insert(
          BranchesCompanion.insert(
            id: id,
            merchantId: benchmarkMerchant,
            name: 'Branch $branch',
            branchCode: 'B$branch',
          ),
        );
    await db
        .into(db.units)
        .insert(
          UnitsCompanion.insert(
            id: 'unit-$branch',
            merchantId: benchmarkMerchant,
            branchId: Value(id),
            name: 'Piece',
            symbol: 'pc',
          ),
        );
    await db
        .into(db.customers)
        .insert(
          CustomersCompanion.insert(
            id: 'customer-$branch',
            merchantId: benchmarkMerchant,
            branchId: Value(id),
            name: 'Walk-in',
            isWalkIn: const Value(true),
          ),
        );
    await db.transaction(() async {
      await db.customStatement('''
        WITH RECURSIVE n(i) AS (SELECT 0 UNION ALL SELECT i + 1 FROM n WHERE i < 4999)
        INSERT INTO products (id, merchant_id, branch_id, name, barcode, base_unit_id, default_selling_price, purchase_cost)
        SELECT 'product-$branch-' || i, '$benchmarkMerchant', '$id',
          'Product ' || printf('%04d', i), 'barcode-$branch-' || i, 'unit-$branch', 123, 80 FROM n
      ''');
      await db.customStatement('''
        WITH RECURSIVE n(i) AS (SELECT 0 UNION ALL SELECT i + 1 FROM n WHERE i < 49999)
        INSERT INTO sales (id, merchant_id, branch_id, invoice_number, customer_id, subtotal, total_amount, paid_amount, created_at, updated_at)
        SELECT 'sale-$branch-' || i, '$benchmarkMerchant', '$id', 'INV-$branch-' || i,
          'customer-$branch', 123, 123, 123,
          CASE WHEN i < 10000 THEN 1706745600 ELSE 1717200000 END,
          CASE WHEN i < 10000 THEN 1706745600 ELSE 1717200000 END FROM n
      ''');
      await db.customStatement('''
        WITH RECURSIVE n(i) AS (SELECT 0 UNION ALL SELECT i + 1 FROM n WHERE i < 49999)
        INSERT INTO sale_items (id, sale_id, product_id, product_name, unit_id, unit_name,
          quantity_value, quantity_scale, unit_price, cost_price_snapshot, total_price)
        SELECT 'item-$branch-' || i, 'sale-$branch-' || i, 'product-$branch-' || (i % 5000),
          'Product ' || printf('%04d', i % 5000), 'unit-$branch', 'Piece', 1, 1, 123, 80, 123 FROM n
      ''');
    });
  }
}
