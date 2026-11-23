import 'package:drift/drift.dart' hide Column, isNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mini_business_os/core/database/app_database.dart';
import 'package:mini_business_os/features/reports/data/repositories/report_repository_impl.dart';
import 'package:mini_business_os/features/reports/data/services/csv_export_service.dart';
import 'package:mini_business_os/features/reports/domain/models/daily_closing_summary.dart';
import 'package:mini_business_os/features/reports/domain/models/report_date_filter.dart';

void main() {
  late AppDatabase db;
  late ReportRepositoryImpl repo;
  late CsvExportService csvService;

  const merchantId = 'm-test';
  const branchId = 'b-test';
  final today = DateTime(2026, 9, 10, 12, 0);

  setUp(() async {
    db = AppDatabase.forTesting(NativeDatabase.memory());
    repo = ReportRepositoryImpl(db);
    csvService = CsvExportService();

    // 1. Seed Merchant, Branch, User
    await db.into(db.merchants).insert(
          MerchantsCompanion.insert(
            id: merchantId,
            merchantCode: 'M-001',
            businessName: 'متجر الأنوار الحديث',
            businessPreset: 'general_retail',
          ),
        );

    await db.into(db.branches).insert(
          BranchesCompanion.insert(
            id: branchId,
            merchantId: merchantId,
            name: 'الفرع الرئيسي',
            branchCode: 'B-01',
          ),
        );

    await db.into(db.users).insert(
          UsersCompanion.insert(
            id: 'u-1',
            merchantId: merchantId,
            name: 'أحمد محمود',
            pinHash: 'hashed-pin',
            role: 'cashier',
          ),
        );

    // 2. Seed Units & Categories & Products
    await db.into(db.units).insert(
          UnitsCompanion.insert(
            id: 'unit-piece',
            merchantId: merchantId,
            branchId: const Value(branchId),
            name: 'قطعة',
            symbol: 'PCS',
            scale: const Value(1),
          ),
        );

    await db.into(db.categories).insert(
          CategoriesCompanion.insert(
            id: 'cat-grocery',
            merchantId: merchantId,
            branchId: const Value(branchId),
            name: 'بقالة ومواد غذائية',
          ),
        );

    await db.into(db.products).insert(
          ProductsCompanion.insert(
            id: 'p-tea',
            merchantId: merchantId,
            branchId: const Value(branchId),
            name: 'شاي العروسة 250جم',
            baseUnitId: 'unit-piece',
            categoryId: const Value('cat-grocery'),
            defaultSellingPrice: 5000, // 50.00 EGP
            purchaseCost: 4000, // 40.00 EGP
          ),
        );

    await db.into(db.stockLevels).insert(
          StockLevelsCompanion.insert(
            id: 'stock-tea',
            merchantId: merchantId,
            branchId: branchId,
            productId: 'p-tea',
            currentQuantityValue: BigInt.from(20),
            quantityScale: const Value(1),
            averageCost: const Value(4000),
          ),
        );

    // 3. Seed Customers & Suppliers
    await db.into(db.customers).insert(
          CustomersCompanion.insert(
            id: 'cust-1',
            merchantId: merchantId,
            branchId: const Value(branchId),
            name: 'عميل آجل ممتاز',
            currentBalance: const Value(15000), // 150.00 EGP debt
          ),
        );

    await db.into(db.suppliers).insert(
          SuppliersCompanion.insert(
            id: 'supp-1',
            merchantId: merchantId,
            branchId: const Value(branchId),
            name: 'شركة الأغذية المتحدة',
            currentBalance: const Value(30000), // 300.00 EGP payable
          ),
        );

    // 4. Seed Money Accounts
    await db.into(db.moneyAccounts).insert(
          MoneyAccountsCompanion.insert(
            id: 'acc-drawer',
            merchantId: merchantId,
            name: 'خزينة الكاشير',
            type: 'cash',
          ),
        );

    // 5. Seed Sale, Items and Payments
    await db.into(db.sales).insert(
          SalesCompanion.insert(
            id: 'sale-1',
            merchantId: merchantId,
            branchId: branchId,
            cashierId: const Value('u-1'),
            invoiceNumber: 'INV-1001',
            customerId: 'cust-1',
            subtotal: 10000, // 100.00 EGP (2 x 50)
            discountAmount: const Value(500), // 5.00 EGP
            taxAmount: const Value(0),
            totalAmount: 9500, // 95.00 EGP
            paidAmount: const Value(9500),
            remainingAmount: const Value(0),
            paymentStatus: const Value('paid'),
            status: const Value('completed'),
            createdAt: Value(today),
          ),
        );

    await db.into(db.saleItems).insert(
          SaleItemsCompanion.insert(
            id: 'item-1',
            saleId: 'sale-1',
            productId: 'p-tea',
            productName: 'شاي العروسة 250جم',
            unitId: 'unit-piece',
            unitName: 'قطعة',
            quantityValue: 2,
            quantityScale: 1,
            unitPrice: 5000,
            costPriceSnapshot: const Value(4000), // 40.00 EGP cost
            discountAmount: const Value(500),
            totalPrice: 9500,
            createdAt: Value(today),
          ),
        );

    await db.into(db.payments).insert(
          PaymentsCompanion.insert(
            id: 'pay-1',
            merchantId: merchantId,
            branchId: branchId,
            saleId: 'sale-1',
            moneyAccountId: 'acc-drawer',
            amount: 9500,
            paymentMethod: 'cash',
            createdAt: Value(today),
          ),
        );

    // 6. Seed Expense
    await db.into(db.expenses).insert(
          ExpensesCompanion.insert(
            id: 'exp-1',
            merchantId: merchantId,
            branchId: branchId,
            moneyAccountId: 'acc-drawer',
            categoryId: 'hospitality',
            categoryName: 'ضيافة وبوفيه',
            amount: 1500, // 15.00 EGP
            expenseDate: today,
            createdAt: Value(today),
          ),
        );

    // 7. Seed Cash Shift
    await db.into(db.cashShifts).insert(
          CashShiftsCompanion.insert(
            id: 'shift-1',
            merchantId: merchantId,
            branchId: branchId,
            userId: const Value('u-1'),
            shiftNumber: 1,
            openedAt: today.subtract(const Duration(hours: 5)),
            openingCash: 50000, // 500.00 EGP
            expectedCash: const Value(58000),
            actualCash: const Value(58000),
            variance: const Value(0),
            status: const Value('closed'),
            closedAt: Value(today),
          ),
        );
  });

  tearDown(() async {
    await db.close();
  });

  group('ReportRepositoryImpl Integration Tests', () {
    test('the same posting instant belongs to different branch business dates', () async {
      final at = DateTime.utc(2026, 9, 10, 2);
      await db.update(db.sales).write(SalesCompanion(createdAt: Value(at)));
      await db.into(db.branches).insert(BranchesCompanion.insert(
        id: 'new-york-branch',
        merchantId: merchantId,
        branchCode: 'NY',
        name: 'New York',
        businessTimeZone: const Value('America/New_York'),
      ));
      await db.into(db.customers).insert(CustomersCompanion.insert(
        id: 'ny-customer',
        merchantId: merchantId,
        branchId: const Value('new-york-branch'),
        name: 'Customer',
      ));
      final sale = await db.select(db.sales).getSingle();
      await db.into(db.sales).insert(sale.copyWith(
        id: 'ny-sale',
        invoiceNumber: 'NY-01',
        branchId: 'new-york-branch',
        customerId: 'ny-customer',
      ));

      Future<DailyClosingSummary> close(String branch, int day) =>
          repo.getDailyClosingSummary(
            merchantId: merchantId,
            branchId: branch,
            date: DateTime.utc(2026, 9, day),
          );
      expect((await close(branchId, 10)).salesCount, 1);
      expect((await close('new-york-branch', 10)).salesCount, 0);
      expect((await close('new-york-branch', 9)).salesCount, 1);
      final allBranches = await repo.getDailyClosingSummary(
        merchantId: merchantId,
        date: DateTime.utc(2026, 9, 10),
      );
      expect(allBranches.salesCount, 1);
      final period = ReportDateRange.fromType(
        ReportDateFilterType.today,
        nowOverride: at,
        businessTimeZoneId: 'America/New_York',
      );
      final sales = await repo.getSalesReport(
        merchantId: merchantId,
        branchId: 'new-york-branch',
        startDate: period.startInclusive,
        endDate: period.endExclusive,
      );
      expect(sales.invoicesCount, 1);
      expect(csvService.exportSalesReport(sales), contains('الفترة من,2026-09-09,إلى,2026-09-09'));
    });

    test('reports reconcile taxed sales and returns before next midnight', () async {
      await db.update(db.sales).write(const SalesCompanion(
        discountAmount: Value(0),
        totalAmount: Value(11400),
        taxAmount: Value(1400),
      ));
      final after = DateTime(today.year, today.month, today.day + 1);
      final original = await db.select(db.sales).getSingle();
      await db.into(db.sales).insert(original.copyWith(
        id: 'next-sale',
        invoiceNumber: 'NEXT',
        createdAt: after,
      ));
      await db.into(db.branches).insert(BranchesCompanion.insert(
        id: 'tax-other-branch',
        merchantId: merchantId,
        branchCode: 'TAX-OTHER',
        name: 'Other branch',
      ));
      await db.into(db.customers).insert(CustomersCompanion.insert(
        id: 'other-customer',
        merchantId: merchantId,
        branchId: const Value('tax-other-branch'),
        name: 'Other customer',
      ));
      await db.into(db.sales).insert(original.copyWith(
        id: 'other-sale',
        invoiceNumber: 'OTHER',
        branchId: 'tax-other-branch',
        customerId: 'other-customer',
      ));
      await db.update(db.saleItems).write(SaleItemsCompanion(
        lineNetAmount: const Value(10000),
        issuedInventoryValue: Value(BigInt.from(600000)),
      ));
      await db.into(db.returns).insert(ReturnsCompanion.insert(
        id: 'return-1',
        merchantId: merchantId,
        branchId: branchId,
        returnNumber: 'RET-1',
        returnType: 'sale_return',
        sourceInvoiceId: const Value('sale-1'),
        subtotal: 2000,
        taxAmount: const Value(280),
        totalAmount: 2280,
        refundMethod: 'customer_balance',
        createdAt: Value(today),
      ));
      await db.into(db.returnItems).insert(ReturnItemsCompanion.insert(
        id: 'return-line',
        returnId: 'return-1',
        productId: 'p-tea',
        productName: 'Tea',
        quantity: 1,
        quantityScale: const Value(1),
        allocatedInventoryValue: Value(BigInt.from(300000)),
        unitCost: 3000,
        unitPrice: 2000,
        lineTaxAmount: const Value(280),
        totalAmount: 2280,
      ));
      final start = DateTime(today.year, today.month, today.day);
      final sales = await repo.getSalesReport(
        merchantId: merchantId, branchId: branchId, startDate: start, endDate: after,
      );
      final closing = await repo.getDailyClosingSummary(
        merchantId: merchantId, branchId: branchId, date: today,
      );
      final profit = await repo.getProfitLossReport(
        merchantId: merchantId, branchId: branchId, startDate: start, endDate: after,
      );
      expect(sales.invoicesCount, 1);
      expect(sales.netSales.minorUnits, 8000);
      expect(closing.netSales, sales.netSales);
      expect(profit.netSalesRevenue, sales.netSales);
      expect(sales.netTax.minorUnits, 1120);
      expect(closing.netTax, sales.netTax);
      expect(profit.netTax, sales.netTax);
      expect(sales.totalRefunds.minorUnits, 2280);
      expect(sales.salesByStaff.single.totalRevenue, sales.netSales);
      expect(sales.topProducts.single.totalRevenue, sales.netSales);
      expect(sales.topProducts.single.estimatedCost, profit.costOfGoodsSold);
      expect(profit.costOfGoodsSold.minorUnits, 3000);
      expect(closing.estimatedCostOfGoods, profit.costOfGoodsSold);
      expect(closing.estimatedGrossProfit, profit.grossProfit);
      expect(closing.hasEstimatedCosts, isFalse);
      expect(profit.hasEstimatedCosts, isFalse);
      final sameWindowUtc = await repo.getProfitLossReport(
        merchantId: merchantId,
        branchId: branchId,
        startDate: start.toUtc(),
        endDate: after.toUtc(),
      );
      expect(sameWindowUtc.netSalesRevenue, profit.netSalesRevenue);
      expect(sameWindowUtc.netTax, profit.netTax);
      final taxRow = 'صافي ضريبة المبيعات,${sales.netTax.formatted}';
      expect(csvService.exportSalesReport(sales), contains(taxRow));
      expect(csvService.exportDailyClosing(closing), contains(taxRow));
      expect(csvService.exportProfitLoss(profit), contains(taxRow));
    });

    test('getDailyClosingSummary correctly aggregates sales, cogs, profit, expenses and shift', () async {
      final summary = await repo.getDailyClosingSummary(
        merchantId: merchantId,
        branchId: branchId,
        date: today,
      );

      expect(summary.salesCount, 1);
      expect(summary.grossSales.minorUnits, 10000); // 100.00 EGP
      expect(summary.totalDiscounts.minorUnits, 500); // 5.00 EGP
      expect(summary.netSales.minorUnits, 9500); // 95.00 EGP
      expect(summary.cashSales.minorUnits, 9500);
      expect(summary.totalExpenses.minorUnits, 1500); // 15.00 EGP
      expect(summary.expensesCount, 1);

      // COGS = 2 * 40.00 = 80.00 EGP (8,000 cents)
      expect(summary.estimatedCostOfGoods.minorUnits, 8000);
      expect(summary.hasEstimatedCosts, isTrue);
      // Gross Profit = 95.00 - 80.00 = 15.00 EGP (1,500 cents)
      expect(summary.estimatedGrossProfit.minorUnits, 1500);
      // Net Profit = 15.00 - 15.00 = 0.00 EGP (0 cents)
      expect(summary.netProfitAfterExpenses.minorUnits, 0);

      // Shift metrics
      expect(summary.openingCash.minorUnits, 50000);
      expect(summary.actualCash.minorUnits, 58000);
      expect(summary.cashVariance.minorUnits, 0);
    });

    test('daily net collections count posted customer money once and exclude transfers', () async {
      await db.into(db.moneyAccounts).insert(MoneyAccountsCompanion.insert(
        id: 'acc-bank',
        merchantId: merchantId,
        branchId: const Value(branchId),
        name: 'Bank',
        type: 'bank',
      ));
      final nextDay = DateTime(today.year, today.month, today.day + 1);
      for (final (id, kind, amount, account, date) in [
        ('sale-1', 'sale', 9500, 'acc-drawer', today),
        ('receipt', 'customer_receipt', 2500, 'acc-bank', today),
        ('refund', 'customer_refund', -1500, 'acc-bank', today),
        ('cancelled-sale', 'sale_cancellation', -500, 'acc-bank', today),
        ('supplier', 'supplier_refund', 8000, 'acc-bank', today),
        ('transfer-out', 'transfer', -2000, 'acc-drawer', today),
        ('transfer-in', 'transfer', 2000, 'acc-bank', today),
        ('next-sale', 'sale', 5000, 'acc-drawer', nextDay),
      ]) {
        await db.into(db.moneyAccountMovements).insert(MoneyAccountMovementsCompanion.insert(
          id: id,
          merchantId: merchantId,
          branchId: branchId,
          accountId: account,
          transactionId: id.startsWith('transfer-') ? 'transfer' : id,
          kind: kind,
          signedAmount: amount,
          currency: 'EGP',
          effectiveAt: date,
        ));
      }
      final report = await repo.getDailyClosingSummary(
        merchantId: merchantId,
        branchId: branchId,
        date: today,
      );
      expect(report.cashSales.minorUnits, 9500);
      expect(report.netCollections.minorUnits, 10000);
      expect(csvService.exportDailyClosing(report), contains('صافي التحصيل المؤكد,${report.netCollections.formatted}'));
    });

    test('getSalesReport aggregates top products, category breakdown, and staff cashier performance', () async {
      final start = today.subtract(const Duration(days: 1));
      final end = today.add(const Duration(days: 1));

      final report = await repo.getSalesReport(
        merchantId: merchantId,
        branchId: branchId,
        startDate: start,
        endDate: end,
      );

      expect(report.invoicesCount, 1);
      expect(report.netSales.minorUnits, 9500);
      expect(report.topProducts.length, 1);
      expect(report.topProducts.first.productName, 'شاي العروسة 250جم');
      expect(report.topProducts.first.quantitySold.rawValue, 2);
      expect(report.topProducts.first.totalRevenue.minorUnits, 9500);
      expect(report.topProducts.first.estimatedProfit.minorUnits, 1500);

      expect(report.salesByCategory.length, 1);
      expect(report.salesByCategory.first.categoryName, 'بقالة ومواد غذائية');

      expect(report.salesByStaff.length, 1);
      expect(report.salesByStaff.first.staffName, 'أحمد محمود');
    });

    test('getInventoryValuationReport computes stock capital cost and potential retail value', () async {
      final report = await repo.getInventoryValuationReport(
        merchantId: merchantId,
        branchId: branchId,
      );

      expect(report.totalUniqueProducts, 1);
      // 20 items in stock * 40.00 cost = 800.00 EGP (80,000 cents)
      expect(report.totalCostValue.minorUnits, 80000);
      // 20 items in stock * 50.00 selling price = 1000.00 EGP (100,000 cents)
      expect(report.totalRetailValue.minorUnits, 100000);
      // Potential profit = 1,000 - 800 = 200.00 EGP (20,000 cents)
      expect(report.potentialGrossProfit.minorUnits, 20000);
    });

    test('branch reports exclude another catalog while retaining historical inventory value', () async {
      const otherBranch = 'other-branch';
      await db.into(db.branches).insert(BranchesCompanion.insert(
        id: otherBranch, branchCode: 'B-02', merchantId: merchantId, name: 'Other branch',
      ));
      final empty = await repo.getInventoryValuationReport(merchantId: merchantId, branchId: otherBranch);
      expect(empty.totalUniqueProducts, 0);
      await db.into(db.stockLevels).insert(StockLevelsCompanion.insert(
        id: 'legacy-other-stock', merchantId: merchantId, branchId: otherBranch,
        productId: 'p-tea', currentQuantityValue: BigInt.two, averageCost: const Value(4000),
      ));

      final historical = await repo.getInventoryValuationReport(merchantId: merchantId, branchId: otherBranch);
      expect(historical.totalCostValue.minorUnits, 8000);
      expect(historical.lowStockItems, isEmpty);
      final consolidated = await repo.getInventoryValuationReport(merchantId: merchantId);
      expect(consolidated.totalCostValue.minorUnits, 88000);
    });

    test('getDebtsAgingReport extracts customer debts and supplier payables', () async {
      final report = await repo.getDebtsAgingReport(
        merchantId: merchantId,
        branchId: branchId,
      );

      expect(report.totalCustomerReceivables.minorUnits, 15000); // 150.00 EGP
      expect(report.topDebtorCustomers.length, 1);
      expect(report.topDebtorCustomers.first.name, 'عميل آجل ممتاز');
      expect(report.topDebtorCustomers.first.lastTransactionDate, isNull);
      expect(report.receivables0To30.minorUnits, 0);
      expect(report.receivablesWithoutVerifiedDueDate.minorUnits, 15000);

      expect(report.totalSupplierPayables.minorUnits, 30000); // 300.00 EGP
      expect(report.topCreditorSuppliers.length, 1);
      expect(report.topCreditorSuppliers.first.name, 'شركة الأغذية المتحدة');
    });

    test('debts and advances stay separate within a branch even for inactive parties', () async {
      await db.update(db.merchants).write(const MerchantsCompanion(currency: Value('USD')));
      await db.update(db.customers).write(const CustomersCompanion(isActive: Value(false)));
      await db.into(db.branches).insert(BranchesCompanion.insert(
        id: 'advance-branch',
        merchantId: merchantId,
        branchCode: 'ADV',
        name: 'Other branch',
      ));
      for (final (id, branch, amount) in [('local', branchId, -2500), ('other', 'advance-branch', -9000)]) {
        await db.into(db.customers).insert(CustomersCompanion.insert(
          id: 'advance-customer-$id',
          merchantId: merchantId,
          branchId: Value(branch),
          name: 'Customer credit',
          currentBalance: Value(amount),
        ));
        await db.into(db.suppliers).insert(SuppliersCompanion.insert(
          id: 'advance-supplier-$id',
          merchantId: merchantId,
          branchId: Value(branch),
          name: 'Supplier advance',
          currentBalance: Value(amount * 2),
          isActive: const Value(false),
        ));
      }
      final report = await repo.getDebtsAgingReport(
        merchantId: merchantId,
        branchId: branchId,
      );
      expect(report.totalCustomerReceivables.minorUnits, 15000);
      expect(report.totalSupplierPayables.minorUnits, 30000);
      expect(report.customerCredits.minorUnits, 2500);
      expect(report.supplierAdvances.minorUnits, 5000);
      expect(report.customerCredits.currency.code, 'USD');
      final csv = csvService.exportDebtsAging(report);
      expect(csv, contains('أرصدة دائنة للعملاء,${report.customerCredits.formatted}'));
      expect(csv, contains('دفعات مقدّمة للموردين,${report.supplierAdvances.formatted}'));
      expect(csv, contains('ديون بلا موعد استحقاق مؤكد,${report.receivablesWithoutVerifiedDueDate.formatted}'));
    });

    test('getProfitLossReport computes P&L accurately', () async {
      final start = today.subtract(const Duration(days: 1));
      final end = today.add(const Duration(days: 1));

      final report = await repo.getProfitLossReport(
        merchantId: merchantId,
        branchId: branchId,
        startDate: start,
        endDate: end,
      );

      expect(report.netSalesRevenue.minorUnits, 9500);
      expect(report.costOfGoodsSold.minorUnits, 8000);
      expect(report.grossProfit.minorUnits, 1500);
      expect(report.operatingExpenses.minorUnits, 1500);
      expect(report.netProfit.minorUnits, 0);
    });

    test('CsvExportService generates valid RFC-4180 CSV with UTF-8 BOM', () {
      final summary = DailyClosingSummary.empty(merchantId: merchantId, date: today);
      final csv = csvService.exportDailyClosing(summary);

      // Verify UTF-8 BOM prefix
      expect(csv.startsWith('\uFEFF'), isTrue);
      expect(csv.contains('تقرير إقفال اليومية'), isTrue);
      expect(csv.contains('إجمالي المبيعات'), isTrue);
    });
  });
}
