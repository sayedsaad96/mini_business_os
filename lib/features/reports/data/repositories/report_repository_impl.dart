import 'package:drift/drift.dart';
import '../../../../core/database/app_database.dart';
import '../../../../core/database/invoice_revision_snapshot.dart';
import '../../../../core/database/invoice_price_revision.dart';
import '../../../../core/database/money_account_ledger.dart';
import '../../../../core/database/sale_return_price_credit.dart';
import '../../../../core/database/tables/returns_table.dart';
import '../../../../core/database/tables/sales_table.dart';
import '../../../../core/money/money.dart';
import '../../../../core/quantity/quantity.dart';
import '../../../../core/quantity/stock_valuation.dart';
import '../../../../core/time/business_time_zone.dart';
import '../../../parties/data/services/payment_allocator.dart';
import '../../domain/models/daily_closing_summary.dart';
import '../../domain/models/debts_aging_report.dart';
import '../../domain/models/inventory_valuation_report.dart';
import '../../domain/models/profit_loss_report.dart';
import '../../domain/models/sales_report.dart';
import '../../domain/repositories/report_repository.dart';
import '../services/debts_aging_query.dart';

class ReportRepositoryImpl implements ReportRepository {
  final AppDatabase _db;

  ReportRepositoryImpl(this._db);

  @override
  Future<DailyClosingSummary> getDailyClosingSummary({
    required String merchantId,
    String? branchId,
    required DateTime date,
  }) => _db.transaction(() async {
    final days = await _branchDays(merchantId, branchId, date);
    final currency = await PaymentAllocator(_db).findCurrency(merchantId);
    var netCollectionMinor = BigInt.zero;
    var saleCredits = 0;
    var saleTaxCredits = 0;
    var saleRefunds = 0;
    var purchaseRefunds = 0;
    for (final day in days) {
      if (currency != null) {
        final collected = await MoneyAccountLedger(_db).netCustomerCollections(
          merchantId: merchantId,
          branchId: day.branchId,
          currency: currency.code,
          start: day.start,
          end: day.end,
        );
        netCollectionMinor += BigInt.from(collected);
      }
      final sale = await invoicePriceAdjustmentsInRange(
        _db,
        merchantId: merchantId,
        branchId: day.branchId,
        invoiceKind: 'sale',
        start: day.start,
        end: day.end,
      );
      saleCredits += sale.credits;
      saleTaxCredits += sale.taxCredits;
      saleRefunds += sale.refunds;
      final purchase = await invoicePriceAdjustmentsInRange(
        _db,
        merchantId: merchantId,
        branchId: day.branchId,
        invoiceKind: 'purchase',
        start: day.start,
        end: day.end,
      );
      purchaseRefunds += purchase.refunds;
    }
    final netCollections = currency == null
        ? Money.zero()
        : Money(MoneyAccountLedger.checkedMinorUnits(netCollectionMinor), currency: currency);


    final sales = _db.sales;
    final saleScope = _invoiceScope(
      sales, merchantId, branchId, _onBranchDays(sales.createdAt, sales.branchId, days),
    );
    final salesList = await (_db.select(sales)..where((_) => saleScope)).get();

    var grossSalesMinor = 0;
    var netSalesMinor = 0;
    var discountsMinor = 0;
    var creditSalesMinor = 0;

    for (final s in salesList) {
      grossSalesMinor += (s.subtotal + s.taxAmount);
      netSalesMinor += s.totalAmount;
      discountsMinor += s.discountAmount;
      creditSalesMinor += s.remainingAmount;
    }

    final salesCount = salesList.length;
    final averageInvoiceValue = salesCount > 0
        ? Money(netSalesMinor ~/ salesCount)
        : Money.zero();
    // 2. Payments breakdown
    final paymentsQuery = _db.select(_db.payments)
      ..where((p) {
        var predicate = p.merchantId.equals(merchantId) &
            _onBranchDays(p.createdAt, p.branchId, days);
        if (branchId != null) {
          predicate = predicate & p.branchId.equals(branchId);
        }
        return predicate;
      });
    final paymentsList = await paymentsQuery.get();

    var cashSalesMinor = 0;
    var cardSalesMinor = 0;
    var instaPaySalesMinor = 0;
    var vodafoneCashSalesMinor = 0;

    for (final p in paymentsList) {
      final method = p.paymentMethod.toLowerCase();
      if (method == 'cash') {
        cashSalesMinor += p.amount;
      } else if (method == 'card') {
        cardSalesMinor += p.amount;
      } else if (method == 'instapay') {
        instaPaySalesMinor += p.amount;
      } else if (method == 'wallet' || method.contains('vodafone')) {
        vodafoneCashSalesMinor += p.amount;
      } else {
        // Fallback or other electronic methods
        cardSalesMinor += p.amount;
      }
    }

    // 3. Returns & Refunds
    final returnsQuery = _db.select(_db.returns)
      ..where((r) {
        var predicate = r.merchantId.equals(merchantId) &
            r.returnType.equals('sale_return') &
            _onBranchDays(r.createdAt, r.branchId, days);
        if (branchId != null) {
          predicate = predicate & r.branchId.equals(branchId);
        }
        return predicate;
      });
    final returnsList = await returnsQuery.get();

    var totalRefundsMinor = 0;
    for (final r in returnsList) {
      totalRefundsMinor += r.totalAmount;
    }
    final returnsCount = returnsList.length;

    // 4. Expenses
    final expensesQuery = _db.select(_db.expenses)
      ..where((e) {
        var predicate = e.merchantId.equals(merchantId) &
            _onBranchDays(e.expenseDate, e.branchId, days);
        if (branchId != null) {
          predicate = predicate & e.branchId.equals(branchId);
        }
        return predicate;
      });
    final expensesList = await expensesQuery.get();

    var totalExpensesMinor = 0;
    for (final e in expensesList) {
      totalExpensesMinor += e.amount;
    }
    final expensesCount = expensesList.length;

    // 5. Cash Shifts Reconciliation
    final shiftsQuery = _db.select(_db.cashShifts)
      ..where((s) {
        var predicate = s.merchantId.equals(merchantId) &
            _onBranchDays(s.openedAt, s.branchId, days);
        if (branchId != null) {
          predicate = predicate & s.branchId.equals(branchId);
        }
        return predicate;
      });
    final shiftsList = await shiftsQuery.get();

    var openingCashMinor = 0;
    var expectedCashMinor = 0;
    var actualCashMinor = 0;
    var cashVarianceMinor = 0;

    for (final sh in shiftsList) {
      openingCashMinor += sh.openingCash;
      expectedCashMinor += (sh.expectedCash ?? 0);
      actualCashMinor += (sh.actualCash ?? 0);
      cashVarianceMinor += (sh.variance ?? 0);
    }

    final net = _netSales(
      salesList, returnsList, saleCredits, saleTaxCredits,
    );
    final profit = await _calculateProfit(
      merchantId: merchantId,
      branchId: branchId,
      startDate: days.firstOrNull?.start ?? date,
      endDate: days.firstOrNull?.end ?? date,
      branchDays: days,
      saleScope: saleScope,
      hasSales: salesList.isNotEmpty,
      net: net,
      expensesMinor: totalExpensesMinor,
    );

    return DailyClosingSummary(
      merchantId: merchantId,
      branchId: branchId,
      date: date,
      grossSales: Money(grossSalesMinor),
      netSales: Money(net.revenue),
      netTax: Money(net.tax),
      totalDiscounts: Money(discountsMinor),
      salePriceCredits: Money(saleCredits),
      salePriceRefunds: Money(saleRefunds),
      purchasePriceRefunds: Money(purchaseRefunds),
      totalRefunds: Money(totalRefundsMinor),
      salesCount: salesCount,
      returnsCount: returnsCount,
      averageInvoiceValue: averageInvoiceValue,
      netCollections: netCollections,
      cashSales: Money(cashSalesMinor),
      cardSales: Money(cardSalesMinor),
      instaPaySales: Money(instaPaySalesMinor),
      vodafoneCashSales: Money(vodafoneCashSalesMinor),
      creditSales: Money(creditSalesMinor),
      totalExpenses: Money(totalExpensesMinor),
      expensesCount: expensesCount,
      openingCash: Money(openingCashMinor),
      expectedCash: Money(expectedCashMinor),
      actualCash: Money(actualCashMinor),
      cashVariance: Money(cashVarianceMinor),
      estimatedCostOfGoods: profit.costOfGoodsSold - profit.purchasePriceCostCredit + profit.returnedPurchasePriceCostCredit,
      estimatedGrossProfit: profit.grossProfit,
      netProfitAfterExpenses: profit.netProfit,
      hasEstimatedCosts: profit.hasEstimatedCosts,
    );
  });

  @override
  Future<SalesReport> getSalesReport({
    required String merchantId,
    String? branchId,
    required DateTime startDate,
    required DateTime endDate,
  }) => _db.transaction(() async {

    final sales = _db.sales;
    final saleScope = _invoiceScope(
      sales, merchantId, branchId, _within(sales.createdAt, startDate, endDate),
    );
    final subtotal = sales.subtotal.sum();
    final tax = sales.taxAmount.sum();
    final total = sales.totalAmount.sum();
    final discounts = sales.discountAmount.sum();
    final count = sales.id.count();
    final summarized = await (_db.selectOnly(sales)
          ..addColumns([sales.cashierId, subtotal, tax, total, discounts, count])
          ..where(saleScope)
          ..groupBy([sales.cashierId]))
        .get();

    var grossSalesMinor = 0;
    var netSalesMinor = 0;
    var taxMinor = 0;
    var discountsMinor = 0;
    var invoicesCount = 0;
    final salesByCashierMap = <String, int>{};
    final cashierInvoiceCountMap = <String, int>{};
    for (final group in summarized) {
      final cashier = group.read(sales.cashierId) ?? 'unknown';
      final groupTotal = group.read(total) ?? 0;
      final groupTax = group.read(tax) ?? 0;
      final groupCount = group.read(count) ?? 0;
      grossSalesMinor += (group.read(subtotal) ?? 0) + groupTax;
      netSalesMinor += groupTotal;
      taxMinor += groupTax;
      discountsMinor += group.read(discounts) ?? 0;
      invoicesCount += groupCount;
      salesByCashierMap[cashier] =
          (salesByCashierMap[cashier] ?? 0) + groupTotal - groupTax;
      cashierInvoiceCountMap[cashier] =
          (cashierInvoiceCountMap[cashier] ?? 0) + groupCount;
    }

    final averageInvoiceValue = invoicesCount > 0
        ? Money(netSalesMinor ~/ invoicesCount)
        : Money.zero();
    final revisions = _db.invoiceRevisions;
    final creditQuery = _db.select(revisions).join([
      innerJoin(
        sales,
        sales.id.equalsExp(revisions.invoiceId) &
            sales.merchantId.equalsExp(revisions.merchantId) &
            sales.branchId.equalsExp(revisions.branchId),
      ),
    ])..where(
        revisions.merchantId.equals(merchantId) &
            revisions.invoiceKind.equals('sale') &
            revisions.creditAmount.isNotNull() &
            _within(revisions.createdAt, startDate, endDate) &
            (branchId == null
                ? const Constant(true)
                : revisions.branchId.equals(branchId)),
      );
    final adjustmentsByProduct = <String, _ProductAggregation>{};
    var priceCredits = 0;
    var taxCredits = 0;
    for (final entry in await creditQuery.get()) {
      final revision = entry.readTable(revisions);
      final credit = revision.creditAmount!;
      final tax = revision.taxCreditAmount ?? 0;
      final netCredit = credit - tax;
      final cashier = entry.readTable(sales).cashierId ?? 'unknown';
      priceCredits += credit;
      taxCredits += tax;
      salesByCashierMap.update(
        cashier,
        (revenue) => revenue - netCredit,
        ifAbsent: () => -netCredit,
      );

      final before = InvoiceRevisionSnapshot.decode(revision.beforeSnapshot);
      final after = InvoiceRevisionSnapshot.decode(revision.afterSnapshot);
      final oldPrices = {
        for (final line in before.lines) line['id']: line['unitPrice'],
      };
      final line = after.lines.singleWhere(
        (line) => line['unitPrice'] != oldPrices[line['id']],
      );
      final productId = line['productId'] as String;
      final product = adjustmentsByProduct.putIfAbsent(
        productId,
        () => _ProductAggregation(
          productId: productId,
          name: line['productName'] as String,
          unitName: line['unitName'] as String,
          quantityValue: 0,
          quantityScale: line['quantityScale'] as int,
          revenue: 0,
          cost: BigInt.zero,
        ),
      );
      product.revenue -= netCredit;
    }


    final returns = _db.returns;
    final returnScope = _saleReturnScope(returns, merchantId, branchId) &
        _within(returns.createdAt, startDate, endDate);
    final returnsList = await (_db.select(returns)..where((_) => returnScope)).get();
    var refundsTotalMinor = 0;
    var refundedTaxMinor = 0;
    for (final note in returnsList) {
      refundsTotalMinor += note.totalAmount;
      refundedTaxMinor += note.taxAmount;
    }
    if (returnsList.isNotEmpty) {
      // Aggregate return lines in SQL instead of hydrating every row: the
      // report only needs per-product revenue and resaleable cost credits.
      final lineRows = await _db
          .customSelect(
            '''
      SELECT ri.product_id AS product_id, ri.product_name AS product_name,
             ri.unit_name AS unit_name, ri.quantity_scale AS quantity_scale,
             SUM(ri.total_amount - COALESCE(ri.line_tax_amount, 0)) AS revenue,
             SUM(CASE WHEN ri.condition = 'resaleable'
                      THEN COALESCE(ri.allocated_inventory_value, 0)
                      ELSE 0 END) AS cost
      FROM return_items ri
      JOIN returns r ON r.id = ri.return_id
      WHERE r.merchant_id = ? AND r.return_type = 'sale_return'
        AND r.created_at >= ? AND r.created_at < ?
        ${branchId == null ? '' : 'AND r.branch_id = ?'}
      GROUP BY ri.product_id, ri.quantity_scale
      ''',
            variables: [
              Variable(merchantId),
              Variable(startDate.toUtc()),
              Variable(endDate.toUtc()),
              if (branchId != null) Variable(branchId),
            ],
            readsFrom: {_db.returnItems, returns},
          )
          .get();
      for (final line in lineRows) {
        final productId = line.read<String>('product_id');
        final product = adjustmentsByProduct.putIfAbsent(
          productId,
          () => _ProductAggregation(
            productId: productId,
            name: line.read<String>('product_name'),
            unitName: line.read<String?>('unit_name') ?? '',
            quantityValue: 0,
            quantityScale: line.read<int?>('quantity_scale') ?? 1,
            revenue: 0,
            cost: BigInt.zero,
          ),
        );
        product.revenue -= line.read<int>('revenue');
        product.cost -= BigInt.from(line.read<int>('cost'));
      }
      final originalIds = _db.selectOnly(returns)
        ..addColumns([returns.sourceInvoiceId])
        ..where(returnScope & returns.sourceInvoiceId.isNotNull());
      final returnedSales = await (_db.select(sales)..where(
        (sale) => sale.merchantId.equals(merchantId) & sale.id.isInQuery(originalIds),
      )).get();
      final bySaleId = {for (final sale in returnedSales) sale.id: sale};
      for (final note in returnsList) {
        final original = bySaleId[note.sourceInvoiceId];
        final cashier = original?.branchId == note.branchId
            ? original?.cashierId ?? 'unknown'
            : 'unknown';
        final netReturn = note.totalAmount - note.taxAmount;
        salesByCashierMap.update(
          cashier,
          (revenue) => revenue - netReturn,
          ifAbsent: () => -netReturn,
        );
      }
    }

    // 3. Aggregate Top Products
    final topProducts = <ProductSalesItem>[];
    final categorySalesMap = <String, int>{}; // categoryId -> revenue
    final categoryItemCountMap = <String, int>{};


    if (invoicesCount != 0 || adjustmentsByProduct.isNotEmpty) {
      // Aggregate sale lines per product in SQL. Hydrating every line of a
      // 50,000-invoice period into Dart objects dominated the report time;
      // SQLite now returns one row per product (and quantity scale).
      final productMap = <String, _ProductAggregation>{};

      if (invoicesCount != 0) {
        final itemRows = await _db
            .customSelect(
              '''
      SELECT si.product_id AS product_id, si.product_name AS product_name,
             si.unit_name AS unit_name, si.quantity_scale AS quantity_scale,
             SUM(si.quantity_value) AS quantity_value,
             SUM(COALESCE(si.line_net_amount,
                          si.total_price - COALESCE(si.line_tax_amount, 0))) AS revenue,
             SUM(COALESCE(si.issued_inventory_value, $_estimatedLineCostSql)) AS cost
      FROM sale_items si
      JOIN sales s ON s.id = si.sale_id
      WHERE s.merchant_id = ? AND s.status <> 'cancelled'
        AND s.created_at >= ? AND s.created_at < ?
        ${branchId == null ? '' : 'AND s.branch_id = ?'}
      GROUP BY si.product_id, si.quantity_scale
      ''',
              variables: [
                Variable(merchantId),
                Variable(startDate.toUtc()),
                Variable(endDate.toUtc()),
                if (branchId != null) Variable(branchId),
              ],
              readsFrom: {_db.saleItems, sales},
            )
            .get();

        for (final row in itemRows) {
          final productId = row.read<String>('product_id');
          final existing = productMap[productId];
          if (existing == null) {
            productMap[productId] = _ProductAggregation(
              productId: productId,
              name: row.read<String>('product_name'),
              unitName: row.read<String>('unit_name'),
              quantityValue: row.read<int>('quantity_value'),
              quantityScale: row.read<int>('quantity_scale'),
              revenue: row.read<int>('revenue'),
              cost: BigInt.from(row.read<int>('cost')),
            );
          } else {
            existing.quantityValue += row.read<int>('quantity_value');
            existing.revenue += row.read<int>('revenue');
            existing.cost += BigInt.from(row.read<int>('cost'));
          }
        }
      }

      for (final adjustment in adjustmentsByProduct.values) {
        final existing = productMap[adjustment.productId];
        if (existing == null) {
          productMap[adjustment.productId] = adjustment;
        } else {
          existing.revenue += adjustment.revenue;
          existing.cost += adjustment.cost;
        }
      }

      final sortedProducts = productMap.values.toList()
        ..sort((a, b) => b.revenue.compareTo(a.revenue));

      for (final p in sortedProducts.take(20)) {
        final cost = _costInMinorUnits(p.cost);
        topProducts.add(
          ProductSalesItem(
            productId: p.productId,
            productName: p.name,
            unitName: p.unitName,
            quantitySold: Quantity(p.quantityValue, scale: p.quantityScale),
            totalRevenue: Money(p.revenue),
            estimatedCost: Money(cost),
            estimatedProfit: Money(p.revenue - cost),
          ),
        );
      }


      final productIds = productMap.keys.toList();
      if (productIds.isNotEmpty) {
        final products = _db.products;
        final prodToCat = <String, String?>{};
        const batchSize = 500;
        for (var start = 0; start < productIds.length; start += batchSize) {
          final batch = productIds.skip(start).take(batchSize);
          final rows = await (_db.selectOnly(products)
              ..addColumns([products.id, products.categoryId])
              ..where(products.merchantId.equals(merchantId) & products.id.isIn(batch)))
              .get();
          for (final row in rows) {
            prodToCat[row.read(products.id)!] = row.read(products.categoryId);
          }
        }

        for (final p in productMap.values) {
          final catId = prodToCat[p.productId] ?? 'uncategorized';
          categorySalesMap[catId] = (categorySalesMap[catId] ?? 0) + p.revenue;
          categoryItemCountMap[catId] = (categoryItemCountMap[catId] ?? 0) + 1;
        }
      }
    }

    final allCategories = await (_db.select(_db.categories)
          ..where((c) => c.merchantId.equals(merchantId)))
        .get();
    final catNameMap = {for (var c in allCategories) c.id: c.name};

    final salesByCategory = categorySalesMap.entries.map((e) {
      final name = catNameMap[e.key] ?? (e.key == 'uncategorized' ? 'أصناف عامة' : 'تصنيف غير معروف');
      return CategorySalesItem(
        categoryId: e.key,
        categoryName: name,
        totalRevenue: Money(e.value),
        itemsCount: categoryItemCountMap[e.key] ?? 0,
      );
    }).toList()
      ..sort((a, b) => b.totalRevenue.minorUnits.compareTo(a.totalRevenue.minorUnits));

    // 4. Staff Performance
    final usersList = await (_db.select(_db.users)
          ..where((u) => u.merchantId.equals(merchantId)))
        .get();
    final userNameMap = {for (var u in usersList) u.id: u.name};

    final salesByStaff = salesByCashierMap.entries.map((e) {
      final name = userNameMap[e.key] ?? (e.key == 'unknown' ? 'كاشير عام' : e.key);
      return StaffSalesPerformance(
        staffUserId: e.key,
        staffName: name,
        invoicesCount: cashierInvoiceCountMap[e.key] ?? 0,
        totalRevenue: Money(e.value),
      );
    }).toList()
      ..sort((a, b) => b.totalRevenue.minorUnits.compareTo(a.totalRevenue.minorUnits));


    final payments = _db.payments;
    final paymentAmount = payments.amount.sum();
    final paymentScope = payments.merchantId.equals(merchantId) &
        _within(payments.createdAt, startDate, endDate) &
        (branchId == null ? const Constant(true) : payments.branchId.equals(branchId));
    final paymentTotals = await (_db.selectOnly(payments)
          ..addColumns([payments.paymentMethod, paymentAmount])
          ..where(paymentScope)
          ..groupBy([payments.paymentMethod]))
        .get();
    final paymentBreakdown = {
      for (final row in paymentTotals)
        row.read(payments.paymentMethod)!: Money(row.read(paymentAmount) ?? 0),
    };
    final netTax = taxMinor - taxCredits - refundedTaxMinor;
    final netRevenue = netSalesMinor - priceCredits - refundsTotalMinor - netTax;
    return SalesReport(
      startDate: startDate,
      endDate: endDate,
      businessTimeZoneId: await _branchTimeZone(merchantId, branchId),
      grossSales: Money(grossSalesMinor),
      netSales: Money(netRevenue),
      netTax: Money(netTax),
      totalDiscounts: Money(discountsMinor),
      salePriceCredits: Money(priceCredits),
      totalRefunds: Money(refundsTotalMinor),
      invoicesCount: invoicesCount,
      averageInvoiceValue: averageInvoiceValue,
      topProducts: topProducts,
      salesByCategory: salesByCategory,
      salesByStaff: salesByStaff,
      paymentBreakdown: paymentBreakdown,
    );
  });

  @override
  Future<InventoryValuationReport> getInventoryValuationReport({
    required String merchantId,
    String? branchId,
  }) async {
    // 1. Fetch active products
    final productsQuery = _db.select(_db.products)
      ..where((p) => p.merchantId.equals(merchantId) & p.isActive.equals(true));
    if (branchId != null) {
      final historicalProducts = _db.selectOnly(_db.stockLevels)
        ..addColumns([_db.stockLevels.productId])
        ..where(_db.stockLevels.merchantId.equals(merchantId) &
            _db.stockLevels.branchId.equals(branchId));
      productsQuery.where((p) => p.branchId.equals(branchId) | p.id.isInQuery(historicalProducts));
    }
    final products = await productsQuery.get();

    // 2. Fetch units map
    final unitsList = await (_db.select(_db.units)..where((u) =>
      u.merchantId.equals(merchantId))).get();
    final unitMap = {for (var u in unitsList) u.id: u.name};

    // 3. Fetch stock levels
    final stockQuery = _db.select(_db.stockLevels)
      ..where((s) {
        var predicate = s.merchantId.equals(merchantId);
        if (branchId != null) {
          predicate = predicate & s.branchId.equals(branchId);
        }
        return predicate;
      });
    final stockLevels = await stockQuery.get();

    // Group stock by productId
    final stockMap = <String, List<StockLevelEntry>>{};
    for (final s in stockLevels) {
      (stockMap[s.productId] ??= []).add(s);
    }

    var totalInventoryValue = BigInt.zero;
    var totalRetailMinor = 0;
    var hasEstimatedValuation = false;
    var lowStockCount = 0;
    var outOfStockCount = 0;
    final lowStockItems = <LowStockAlertItem>[];

    for (final p in products) {
      final positions = stockMap[p.id] ?? const <StockLevelEntry>[];
      for (final position in positions) {
        final quantity = position.currentQuantityValue.toInt();
        final scale = position.quantityScale;
        if (scale <= 0 || quantity <= 0) continue;
        final unitCost = (position.inventoryValue != null || position.averageCost > 0)
            ? position.averageCost : p.purchaseCost;
        hasEstimatedValuation |= position.inventoryValue == null;
        totalInventoryValue += position.inventoryValue ?? StockValuation.valueAtUnitCost(
          Quantity(quantity, scale: scale), unitCost > 0 ? unitCost : 0,
        );
        final retailVal = (p.defaultSellingPrice * quantity) ~/ scale;
        if (retailVal > 0) totalRetailMinor += retailVal;
      }

      // Historical balances contribute to valuation independently of catalog ownership.
      if (p.branchId == null || (branchId != null && p.branchId != branchId)) continue;
      final s = positions.where((s) => s.branchId == p.branchId).firstOrNull;
      final qtyVal = s != null ? s.currentQuantityValue.toInt() : 0;
      final scale = s?.quantityScale ?? 1;
      final effectiveCost = (s != null &&
              (s.inventoryValue != null || s.averageCost > 0))
          ? s.averageCost
          : p.purchaseCost;

      final unitName = unitMap[p.baseUnitId] ?? 'قطعة';
      final currentQty = Quantity(qtyVal, scale: scale > 0 ? scale : 1);
      final defaultReorderLevel = Quantity(5, scale: scale > 0 ? scale : 1);

      if (currentQty.rawValue <= 0) {
        outOfStockCount++;
        lowStockItems.add(
          LowStockAlertItem(
            productId: p.id,
            name: p.name,
            currentStock: currentQty,
            reorderLevel: defaultReorderLevel,
            unitName: unitName,
            costPrice: Money(effectiveCost),
            retailPrice: Money(p.defaultSellingPrice),
          ),
        );
      } else if (currentQty.rawValue <= defaultReorderLevel.rawValue) {
        lowStockCount++;
        lowStockItems.add(
          LowStockAlertItem(
            productId: p.id,
            name: p.name,
            currentStock: currentQty,
            reorderLevel: defaultReorderLevel,
            unitName: unitName,
            costPrice: Money(effectiveCost),
            retailPrice: Money(p.defaultSellingPrice),
          ),
        );
      }
    }

    final totalCostMinor = StockValuation.toMinorUnits(totalInventoryValue);
    final potentialProfitMinor = totalRetailMinor - totalCostMinor;

    return InventoryValuationReport(
      totalCostValue: Money(totalCostMinor),
      totalRetailValue: Money(totalRetailMinor),
      potentialGrossProfit: Money(potentialProfitMinor),
      hasEstimatedValuation: hasEstimatedValuation,
      totalUniqueProducts: products.length,
      lowStockCount: lowStockCount,
      outOfStockCount: outOfStockCount,
      lowStockItems: lowStockItems,
    );
  }

  @override
  Future<DebtsAgingReport> getDebtsAgingReport({
    required String merchantId,
    String? branchId,
  }) => loadDebtsAgingReport(_db, merchantId: merchantId, branchId: branchId);

  Future<List<_BranchDay>> _branchDays(
    String merchantId,
    String? branchId,
    DateTime date,
  ) async {
    final query = _db.select(_db.branches)
      ..where((row) => row.merchantId.equals(merchantId));
    if (branchId != null) query.where((row) => row.id.equals(branchId));
    final branches = await query.get();
    final nextDay = DateTime.utc(date.year, date.month, date.day + 1);
    return [
      for (final branch in branches)
        (
          branchId: branch.id,
          start: BusinessTimeZone.startOfDay(date, branch.businessTimeZone),
          end: BusinessTimeZone.startOfDay(nextDay, branch.businessTimeZone),
        ),
    ];
  }

  Future<String> _branchTimeZone(String merchantId, String? branchId) async {
    if (branchId == null) return BusinessTimeZone.defaultId;
    final branch = await (_db.select(_db.branches)..where(
      (row) => row.merchantId.equals(merchantId) & row.id.equals(branchId),
    )).getSingleOrNull();
    return branch?.businessTimeZone ?? BusinessTimeZone.defaultId;
  }

  @override
  Future<ProfitLossReport> getProfitLossReport({
    required String merchantId,
    String? branchId,
    required DateTime startDate,
    required DateTime endDate,
  }) => _db.transaction(() async {

    final sales = _db.sales;
    final saleScope = _invoiceScope(
      sales, merchantId, branchId, _within(sales.createdAt, startDate, endDate),
    );
    final salesList = await (_db.select(sales)..where((_) => saleScope)).get();

    // 3. Fetch Operating Expenses
    final expensesQuery = _db.select(_db.expenses)
      ..where((e) {
        var predicate = e.merchantId.equals(merchantId) &
            _within(e.expenseDate, startDate, endDate);
        if (branchId != null) {
          predicate = predicate & e.branchId.equals(branchId);
        }
        return predicate;
      });
    final expensesList = await expensesQuery.get();

    var expensesMinor = 0;
    for (final e in expensesList) {
      expensesMinor += e.amount;
    }

    final priceAdjustments = await invoicePriceAdjustmentsInRange(
      _db,
      merchantId: merchantId,
      branchId: branchId,
      invoiceKind: 'sale',
      start: startDate,
      end: endDate,
    );
    final returnNote = _db.returns;
    final salesReturns = await (_db.select(returnNote)..where(
      (note) => _saleReturnScope(note, merchantId, branchId) & _within(note.createdAt, startDate, endDate),
    )).get();
    return _calculateProfit(
      merchantId: merchantId,
      branchId: branchId,
      startDate: startDate,
      endDate: endDate,
      saleScope: saleScope,
      hasSales: salesList.isNotEmpty,
      net: _netSales(salesList, salesReturns, priceAdjustments.credits, priceAdjustments.taxCredits),
      expensesMinor: expensesMinor,
      businessTimeZoneId: await _branchTimeZone(merchantId, branchId),
    );
  });

  Future<ProfitLossReport> _calculateProfit({
    required String merchantId,
    required String? branchId,
    required DateTime startDate,
    required DateTime endDate,
    required Expression<bool> saleScope,
    required bool hasSales,
    required ({int revenue, int tax}) net,
    required int expensesMinor,
    String? businessTimeZoneId,
    List<_BranchDay>? branchDays,
  }) async {
    Expression<bool> inPeriod(Expression<DateTime> column, Expression<String> branch) =>
        branchDays == null
            ? _within(column, startDate, endDate)
            : _onBranchDays(column, branch, branchDays);

    // 2. Fetch Cost of Goods Sold with one aggregate query instead of
    // hydrating every sale line in the period.
    var postedCogs = BigInt.zero;
    var hasEstimatedCosts = false;
    if (hasSales) {
      final periodVariables = <Variable>[];
      final String periodSql;
      if (branchDays != null) {
        if (branchDays.isEmpty) {
          periodSql = '1 = 0';
        } else {
          periodSql = branchDays.map((day) {
            periodVariables.addAll([
              Variable(day.branchId),
              Variable(day.start.toUtc()),
              Variable(day.end.toUtc()),
            ]);
            return '(s.branch_id = ? AND s.created_at >= ? AND s.created_at < ?)';
          }).join(' OR ');
        }
      } else {
        periodSql =
            '''(s.created_at >= ? AND s.created_at < ?${branchId == null ? '' : ' AND s.branch_id = ?'})''';
        periodVariables.addAll([
          Variable(startDate.toUtc()),
          Variable(endDate.toUtc()),
          if (branchId != null) Variable(branchId),
        ]);
      }
      final costRows = await _db
          .customSelect(
            '''
      SELECT COALESCE(SUM(COALESCE(si.issued_inventory_value, $_estimatedLineCostSql)), 0) AS cogs,
             COALESCE(SUM(CASE WHEN si.issued_inventory_value IS NULL THEN 1 ELSE 0 END), 0) AS estimated
      FROM sale_items si
      JOIN sales s ON s.id = si.sale_id
      WHERE s.merchant_id = ? AND s.status <> 'cancelled' AND ($periodSql)
      ''',
            variables: [
              Variable(merchantId),
              ...periodVariables,
            ],
            readsFrom: {_db.saleItems, _db.sales},
          )
          .get();
      final costRow = costRows.single;
      postedCogs = BigInt.from(costRow.read<int>('cogs'));
      hasEstimatedCosts = costRow.read<int>('estimated') > 0;
    }

    final returnNote = _db.returns;
    final returnLines = _db.returnItems;
    final returnBranchScope = _saleReturnScope(returnNote, merchantId, branchId);
    final returnScope =
        returnBranchScope &
        inPeriod(returnNote.createdAt, returnNote.branchId);
    final resaleable =
        await (_db.select(returnLines).join([
              innerJoin(
                returnNote,
                returnNote.id.equalsExp(returnLines.returnId),
              ),
            ])..where(
              returnScope &
                  returnLines.condition.equals('resaleable'),
            ))
            .get();
    for (final row in resaleable) {
      final value = row.readTable(returnLines).allocatedInventoryValue;
      if (value == null) {
        hasEstimatedCosts = true;
      } else {
        postedCogs -= value;
      }
    }
    final revisions = _db.invoiceRevisions;
    final revaluation = _db.stockMovements;
    final costCredits =
        await (_db.select(revisions).join([
              innerJoin(
                revaluation,
                revaluation.id.equalsExp(revisions.businessTransactionId),
              ),
            ])..where(
              revisions.merchantId.equals(merchantId) &
                  revisions.invoiceKind.equals('purchase') &
                  inPeriod(revisions.createdAt, revisions.branchId) &
                  revisions.creditAmount.isNotNull() &
                  revisions.taxCreditAmount.isNotNull() &
                  revaluation.merchantId.equalsExp(revisions.merchantId) &
                  revaluation.branchId.equalsExp(revisions.branchId) &
                  revaluation.movementType.equals(
                    purchasePriceRevaluationMovement,
                  ) &
                  revaluation.referenceType.equals('invoice_price_revision') &
                  revaluation.referenceId.equalsExp(revisions.id) &
                  revaluation.inventoryValueDelta.isNotNull() &
                  (branchId == null
                      ? const Constant(true)
                      : revisions.branchId.equals(branchId)),
            ))
            .get();
    var soldCostCredit = BigInt.zero;
    for (final result in costCredits) {
      final revision = result.readTable(revisions);
      final movement = result.readTable(revaluation);
      soldCostCredit +=
          StockValuation.fromMinorUnits(
            revision.creditAmount! - revision.taxCreditAmount!,
          ) +
          movement.inventoryValueDelta!;
    }
    final returnedCredits =
        await (_db.select(revaluation).join([
              innerJoin(
                returnLines,
                returnLines.id.equalsExp(revaluation.referenceId),
              ),
              innerJoin(
                returnNote,
                returnNote.id.equalsExp(returnLines.returnId),
              ),
            ])..where(
              returnBranchScope &
                  inPeriod(revaluation.createdAt, revaluation.branchId) &
                  revaluation.merchantId.equalsExp(returnNote.merchantId) &
                  revaluation.branchId.equalsExp(returnNote.branchId) &
                  revaluation.productId.equalsExp(returnLines.productId) &
                  revaluation.movementType.equals(
                    saleReturnPriceCreditMovement,
                  ) &
                  revaluation.referenceType.isIn([
                    saleReturnPriceCreditReference,
                    historicalReturnPriceCreditReference,
                  ]),
            ))
            .get();
    var returnedCostCredit = BigInt.zero;
    for (final row in returnedCredits) {
      returnedCostCredit -= row.readTable(revaluation).inventoryValueDelta!;
    }
    return ProfitLossReport.calculate(
      startDate: startDate,
      endDate: endDate,
      businessTimeZoneId: businessTimeZoneId,
      netSalesRevenue: Money(net.revenue),
      netTax: Money(net.tax),
      hasEstimatedCosts: hasEstimatedCosts,
      costOfGoodsSold: Money(_costInMinorUnits(postedCogs)),
      purchasePriceCostCredit: Money(
        StockValuation.toMinorUnits(soldCostCredit),
      ),
      returnedPurchasePriceCostCredit: Money(
        StockValuation.toMinorUnits(returnedCostCredit),
      ),
      operatingExpenses: Money(expensesMinor),
    );
  }
}

class _ProductAggregation {
  final String productId;
  final String name;
  final String unitName;
  int quantityValue;
  final int quantityScale;
  int revenue;
  BigInt cost;

  _ProductAggregation({
    required this.productId,
    required this.name,
    required this.unitName,
    required this.quantityValue,
    required this.quantityScale,
    required this.revenue,
    required this.cost,
  });
}

typedef _BranchDay = ({String branchId, DateTime start, DateTime end});

Expression<bool> _onBranchDays(
  Expression<DateTime> column,
  Expression<String> branch,
  List<_BranchDay> days,
) => Expression.or([
  for (final day in days)
    branch.equals(day.branchId) & _within(column, day.start, day.end),
]);

Expression<bool> _within(Expression<DateTime> column, DateTime start, DateTime end) =>
    column.isBiggerOrEqualValue(start.toUtc()) & column.isSmallerThanValue(end.toUtc());

Expression<bool> _invoiceScope(
  Sales sales,
  String merchantId,
  String? branchId,
  Expression<bool> inPeriod,
) => sales.merchantId.equals(merchantId) &
    inPeriod &
    sales.status.isNotIn(['cancelled']) &
    (branchId == null ? const Constant(true) : sales.branchId.equals(branchId));

Expression<bool> _saleReturnScope(Returns note, String merchantId, String? branchId) =>
    note.merchantId.equals(merchantId) &
    note.returnType.equals('sale_return') &
    (branchId == null ? const Constant(true) : note.branchId.equals(branchId));

({int revenue, int tax}) _netSales(
  List<SaleEntry> sales,
  List<ReturnEntry> returns,
  int grossCredits,
  int taxCredits,
) {
  var gross = -grossCredits;
  var tax = -taxCredits;
  for (final sale in sales) {
    gross += sale.totalAmount;
    tax += sale.taxAmount;
  }
  for (final returned in returns) {
    gross -= returned.totalAmount;
    tax -= returned.taxAmount;
  }
  return (revenue: gross - tax, tax: tax);
}

/// Estimated line cost for a `sale_items si` row, computed in SQL:
/// round-half-up of `cost * 100 * quantity * multiplier / scale` in raw
/// inventory units (see StockValuation.roundRatio), zero when the snapshot
/// inputs cannot produce a cost.
const _estimatedLineCostSql = '''
CASE WHEN si.cost_price_snapshot > 0 AND si.quantity_scale > 0
          AND si.quantity_value > 0 AND si.base_unit_multiplier > 0
     THEN ((si.cost_price_snapshot * 100 * si.quantity_value
            * si.base_unit_multiplier * 2 + si.quantity_scale)
           / (2 * si.quantity_scale))
     ELSE 0 END''';

int _costInMinorUnits(BigInt cost) => cost.isNegative
    ? -StockValuation.toMinorUnits(-cost)
    : StockValuation.toMinorUnits(cost);
