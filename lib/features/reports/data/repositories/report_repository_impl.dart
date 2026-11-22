import 'package:drift/drift.dart';
import '../../../../core/database/app_database.dart';
import '../../../../core/database/invoice_revision_snapshot.dart';
import '../../../../core/database/invoice_price_revision.dart';
import '../../../../core/database/sale_return_price_credit.dart';
import '../../../../core/money/money.dart';
import '../../../../core/quantity/quantity.dart';
import '../../../../core/quantity/stock_valuation.dart';
import '../../domain/models/daily_closing_summary.dart';
import '../../domain/models/debts_aging_report.dart';
import '../../domain/models/inventory_valuation_report.dart';
import '../../domain/models/profit_loss_report.dart';
import '../../domain/models/sales_report.dart';
import '../../domain/repositories/report_repository.dart';

class ReportRepositoryImpl implements ReportRepository {
  final AppDatabase _db;

  ReportRepositoryImpl(this._db);

  @override
  Future<DailyClosingSummary> getDailyClosingSummary({
    required String merchantId,
    String? branchId,
    required DateTime date,
  }) async {
    final startOfDay = DateTime(date.year, date.month, date.day, 0, 0, 0);
    final endOfDay = DateTime(date.year, date.month, date.day, 23, 59, 59, 999);

    // 1. Fetch Sales for the day
    final salesQuery = _db.select(_db.sales)
      ..where((s) {
        var predicate = s.merchantId.equals(merchantId) &
            s.createdAt.isBetweenValues(startOfDay, endOfDay) &
            s.status.isNotIn(['cancelled']);
        if (branchId != null) {
          predicate = predicate & s.branchId.equals(branchId);
        }
        return predicate;
      });
    final salesList = await salesQuery.get();

    var grossSalesMinor = 0;
    var netSalesMinor = 0;
    var discountsMinor = 0;
    var creditSalesMinor = 0;
    final saleIds = <String>[];

    for (final s in salesList) {
      grossSalesMinor += (s.subtotal + s.taxAmount);
      netSalesMinor += s.totalAmount;
      discountsMinor += s.discountAmount;
      creditSalesMinor += s.remainingAmount;
      saleIds.add(s.id);
    }

    final salesCount = salesList.length;
    final averageInvoiceValue = salesCount > 0
        ? Money(netSalesMinor ~/ salesCount)
        : Money.zero();
    final priceAdjustments = await invoicePriceAdjustmentsInRange(
      _db,
      merchantId: merchantId,
      branchId: branchId,
      invoiceKind: 'sale',
      start: startOfDay,
      end: endOfDay,
    );
    final purchasePriceAdjustments = await invoicePriceAdjustmentsInRange(
      _db,
      merchantId: merchantId,
      branchId: branchId,
      invoiceKind: 'purchase',
      start: startOfDay,
      end: endOfDay,
    );
    netSalesMinor -= priceAdjustments.credits;

    // 2. Payments breakdown
    final paymentsQuery = _db.select(_db.payments)
      ..where((p) {
        var predicate = p.merchantId.equals(merchantId) &
            p.createdAt.isBetweenValues(startOfDay, endOfDay);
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
            r.createdAt.isBetweenValues(startOfDay, endOfDay);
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
            e.expenseDate.isBetweenValues(startOfDay, endOfDay);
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
            s.openedAt.isBetweenValues(startOfDay, endOfDay);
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

    // 6. Cost of Goods Sold & Profit Estimation
    var cogsMinor = 0;
    if (saleIds.isNotEmpty) {
      final itemsQuery = _db.select(_db.saleItems)
        ..where((i) => i.saleId.isIn(saleIds));
      final itemsList = await itemsQuery.get();

      for (final it in itemsList) {
        if (it.costPriceSnapshot > 0 && it.quantityScale > 0) {
          final lineCost = (it.costPriceSnapshot * it.quantityValue) ~/ it.quantityScale;
          cogsMinor += lineCost;
        }
      }
    }

    final grossProfitMinor = netSalesMinor - cogsMinor;
    final netProfitMinor = grossProfitMinor - totalExpensesMinor;

    return DailyClosingSummary(
      merchantId: merchantId,
      branchId: branchId,
      date: date,
      grossSales: Money(grossSalesMinor),
      netSales: Money(netSalesMinor),
      totalDiscounts: Money(discountsMinor),
      salePriceCredits: Money(priceAdjustments.credits),
      salePriceRefunds: Money(priceAdjustments.refunds),
      purchasePriceRefunds: Money(purchasePriceAdjustments.refunds),
      totalRefunds: Money(totalRefundsMinor),
      salesCount: salesCount,
      returnsCount: returnsCount,
      averageInvoiceValue: averageInvoiceValue,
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
      estimatedCostOfGoods: Money(cogsMinor),
      estimatedGrossProfit: Money(grossProfitMinor),
      netProfitAfterExpenses: Money(netProfitMinor),
    );
  }

  @override
  Future<SalesReport> getSalesReport({
    required String merchantId,
    String? branchId,
    required DateTime startDate,
    required DateTime endDate,
  }) async {
    // 1. Fetch Sales within date bounds
    final salesQuery = _db.select(_db.sales)
      ..where((s) {
        var predicate = s.merchantId.equals(merchantId) &
            s.createdAt.isBetweenValues(startDate, endDate) &
            s.status.isNotIn(['cancelled']);
        if (branchId != null) {
          predicate = predicate & s.branchId.equals(branchId);
        }
        return predicate;
      });
    final salesList = await salesQuery.get();

    var grossSalesMinor = 0;
    var netSalesMinor = 0;
    var discountsMinor = 0;
    final saleIds = <String>[];
    final salesByCashierMap = <String, int>{}; // cashierId -> minorUnits
    final cashierInvoiceCountMap = <String, int>{};

    for (final s in salesList) {
      grossSalesMinor += (s.subtotal + s.taxAmount);
      netSalesMinor += s.totalAmount;
      discountsMinor += s.discountAmount;
      saleIds.add(s.id);

      final cashier = s.cashierId ?? 'unknown';
      salesByCashierMap[cashier] = (salesByCashierMap[cashier] ?? 0) + s.totalAmount;
      cashierInvoiceCountMap[cashier] = (cashierInvoiceCountMap[cashier] ?? 0) + 1;
    }

    final invoicesCount = salesList.length;
    final averageInvoiceValue = invoicesCount > 0
        ? Money(netSalesMinor ~/ invoicesCount)
        : Money.zero();
    final revisions = _db.invoiceRevisions;
    final sales = _db.sales;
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
            revisions.createdAt.isBetweenValues(startDate, endDate) &
            (branchId == null
                ? const Constant(true)
                : revisions.branchId.equals(branchId)),
      );
    final creditsByProduct = <String, _ProductAggregation>{};
    var priceCredits = 0;
    for (final entry in await creditQuery.get()) {
      final revision = entry.readTable(revisions);
      final credit = revision.creditAmount!;
      final cashier = entry.readTable(sales).cashierId ?? 'unknown';
      priceCredits += credit;
      salesByCashierMap.update(
        cashier,
        (revenue) => revenue - credit,
        ifAbsent: () => -credit,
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
      final product = creditsByProduct.putIfAbsent(
        productId,
        () => _ProductAggregation(
          productId: productId,
          name: line['productName'] as String,
          unitName: line['unitName'] as String,
          quantityValue: 0,
          quantityScale: line['quantityScale'] as int,
          revenue: 0,
          cost: 0,
        ),
      );
      product.revenue -= credit - revision.taxCreditAmount!;
    }
    netSalesMinor -= priceCredits;

    // 2. Fetch Returns within range
    final returnsQuery = _db.select(_db.returns)
      ..where((r) {
        var predicate = r.merchantId.equals(merchantId) &
            r.returnType.equals('sale_return') &
            r.createdAt.isBetweenValues(startDate, endDate);
        if (branchId != null) {
          predicate = predicate & r.branchId.equals(branchId);
        }
        return predicate;
      });
    final returnsList = await returnsQuery.get();
    var refundsTotalMinor = 0;
    for (final r in returnsList) {
      refundsTotalMinor += r.totalAmount;
    }

    // 3. Aggregate Top Products
    final topProducts = <ProductSalesItem>[];
    final categorySalesMap = <String, int>{}; // categoryId -> revenue
    final categoryItemCountMap = <String, int>{};

    if (saleIds.isNotEmpty || creditsByProduct.isNotEmpty) {
      final itemsList = saleIds.isEmpty
          ? const <SaleItemEntry>[]
          : await (_db.select(
              _db.saleItems,
            )..where((i) => i.saleId.isIn(saleIds))).get();

      // Group by productId
      final productMap = <String, _ProductAggregation>{};

      for (final it in itemsList) {
        final existing = productMap[it.productId];
        final lineRevenue = it.lineNetAmount ?? it.totalPrice;
        final lineCost = it.costPriceSnapshot > 0 && it.quantityScale > 0
            ? (it.costPriceSnapshot * it.quantityValue) ~/ it.quantityScale
            : 0;

        if (existing == null) {
          productMap[it.productId] = _ProductAggregation(
            productId: it.productId,
            name: it.productName,
            unitName: it.unitName,
            quantityValue: it.quantityValue,
            quantityScale: it.quantityScale,
            revenue: lineRevenue,
            cost: lineCost,
          );
        } else {
          existing.quantityValue += it.quantityValue;
          existing.revenue += lineRevenue;
          existing.cost += lineCost;
        }
      }

      for (final adjustment in creditsByProduct.values) {
        final existing = productMap[adjustment.productId];
        if (existing == null) {
          productMap[adjustment.productId] = adjustment;
        } else {
          existing.revenue += adjustment.revenue;
        }
      }

      final sortedProducts = productMap.values.toList()
        ..sort((a, b) => b.revenue.compareTo(a.revenue));

      for (final p in sortedProducts.take(20)) {
        topProducts.add(
          ProductSalesItem(
            productId: p.productId,
            productName: p.name,
            unitName: p.unitName,
            quantitySold: Quantity(p.quantityValue, scale: p.quantityScale),
            totalRevenue: Money(p.revenue),
            estimatedCost: Money(p.cost),
            estimatedProfit: Money(p.revenue - p.cost),
          ),
        );
      }

      // Fetch categories for products
      final allProductIds = productMap.keys.toList();
      if (allProductIds.isNotEmpty) {
        final productsData = await (_db.select(_db.products)
              ..where((p) => p.id.isIn(allProductIds)))
            .get();
        final prodToCat = {for (var p in productsData) p.id: p.categoryId};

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

    // 5. Payment breakdown
    final payments = await (_db.select(_db.payments)
          ..where((p) {
            var predicate = p.merchantId.equals(merchantId) &
                p.createdAt.isBetweenValues(startDate, endDate);
            if (branchId != null) {
              predicate = predicate & p.branchId.equals(branchId);
            }
            return predicate;
          }))
        .get();

    final paymentBreakdown = <String, Money>{};
    for (final p in payments) {
      final m = p.paymentMethod;
      final current = paymentBreakdown[m] ?? Money.zero();
      paymentBreakdown[m] = Money(current.minorUnits + p.amount);
    }

    return SalesReport(
      startDate: startDate,
      endDate: endDate,
      grossSales: Money(grossSalesMinor),
      netSales: Money(netSalesMinor),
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
  }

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
  }) async {
    final now = DateTime.now();

    // 1. Fetch Customers with positive balance (debtors)
    final customersQuery = _db.select(_db.customers)
      ..where((c) => c.merchantId.equals(merchantId) & c.currentBalance.isBiggerThanValue(0) & c.isActive.equals(true))
      ..orderBy([(c) => OrderingTerm.desc(c.currentBalance)]);
    if (branchId != null) customersQuery.where((c) => c.branchId.equals(branchId));
    final customers = await customersQuery.get();

    var totalCustomerReceivablesMinor = 0;
    var receivables0To30Minor = 0;
    var receivables31To60Minor = 0;
    var receivables60PlusMinor = 0;
    final topDebtorCustomers = <DebtorPartyItem>[];

    for (final c in customers) {
      final bal = c.currentBalance;
      totalCustomerReceivablesMinor += bal;

      final lastDate = c.updatedAt;
      final days = now.difference(lastDate).inDays;

      if (days <= 30) {
        receivables0To30Minor += bal;
      } else if (days <= 60) {
        receivables31To60Minor += bal;
      } else {
        receivables60PlusMinor += bal;
      }

      if (topDebtorCustomers.length < 20) {
        topDebtorCustomers.add(
          DebtorPartyItem(
            partyId: c.id,
            name: c.name,
            phone: c.phone,
            balance: Money(bal),
            lastTransactionDate: lastDate,
            daysSinceLastTransaction: days,
          ),
        );
      }
    }

    // 2. Fetch Suppliers with positive balance (payables)
    final suppliersQuery = _db.select(_db.suppliers)
      ..where((s) => s.merchantId.equals(merchantId) & s.currentBalance.isBiggerThanValue(0) & s.isActive.equals(true))
      ..orderBy([(s) => OrderingTerm.desc(s.currentBalance)]);
    if (branchId != null) suppliersQuery.where((s) => s.branchId.equals(branchId));
    final suppliers = await suppliersQuery.get();

    var totalSupplierPayablesMinor = 0;
    final topCreditorSuppliers = <DebtorPartyItem>[];

    for (final s in suppliers) {
      final bal = s.currentBalance;
      totalSupplierPayablesMinor += bal;

      final lastDate = s.updatedAt;
      final days = now.difference(lastDate).inDays;

      if (topCreditorSuppliers.length < 20) {
        topCreditorSuppliers.add(
          DebtorPartyItem(
            partyId: s.id,
            name: s.name,
            phone: s.phone,
            balance: Money(bal),
            lastTransactionDate: lastDate,
            daysSinceLastTransaction: days,
          ),
        );
      }
    }

    return DebtsAgingReport(
      totalCustomerReceivables: Money(totalCustomerReceivablesMinor),
      totalSupplierPayables: Money(totalSupplierPayablesMinor),
      receivables0To30: Money(receivables0To30Minor),
      receivables31To60: Money(receivables31To60Minor),
      receivables60Plus: Money(receivables60PlusMinor),
      topDebtorCustomers: topDebtorCustomers,
      topCreditorSuppliers: topCreditorSuppliers,
    );
  }

  @override
  Future<ProfitLossReport> getProfitLossReport({
    required String merchantId,
    String? branchId,
    required DateTime startDate,
    required DateTime endDate,
  }) => _db.transaction(() async {
    // 1. Fetch Sales
    final salesQuery = _db.select(_db.sales)
      ..where((s) {
        var predicate = s.merchantId.equals(merchantId) &
            s.createdAt.isBetweenValues(startDate, endDate) &
            s.status.isNotIn(['cancelled']);
        if (branchId != null) {
          predicate = predicate & s.branchId.equals(branchId);
        }
        return predicate;
      });
    final salesList = await salesQuery.get();

    var netSalesMinor = 0;
    final saleIds = <String>[];
    for (final s in salesList) {
      netSalesMinor += s.totalAmount;
      saleIds.add(s.id);
    }

    // 2. Fetch Cost of Goods Sold
    var postedCogs = BigInt.zero;
    if (saleIds.isNotEmpty) {
      final itemsQuery = _db.select(_db.saleItems)
        ..where((i) => i.saleId.isIn(saleIds));
      final itemsList = await itemsQuery.get();

      for (final it in itemsList) {
        if (it.issuedInventoryValue case final issued?) {
          postedCogs += issued;
        } else if (it.costPriceSnapshot > 0 && it.quantityScale > 0) {
          final lineCost =
              (it.costPriceSnapshot * it.quantityValue) ~/ it.quantityScale;
          postedCogs += StockValuation.fromMinorUnits(lineCost);
        }
      }
    }

    // 3. Fetch Operating Expenses
    final expensesQuery = _db.select(_db.expenses)
      ..where((e) {
        var predicate = e.merchantId.equals(merchantId) &
            e.expenseDate.isBetweenValues(startDate, endDate);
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

    final priceCredits = await salePriceCreditsInRange(
      _db,
      merchantId: merchantId,
      branchId: branchId,
      start: startDate,
      end: endDate,
    );
    final returnNote = _db.returns;
    final returnLines = _db.returnItems;
    final returnBranchScope =
        returnNote.merchantId.equals(merchantId) &
        returnNote.returnType.equals('sale_return') &
        (branchId == null
            ? const Constant(true)
            : returnNote.branchId.equals(branchId));
    final returnScope =
        returnBranchScope &
        returnNote.createdAt.isBetweenValues(startDate, endDate);
    final salesReturns = await (_db.select(
      returnNote,
    )..where((_) => returnScope)).get();
    for (final note in salesReturns) {
      netSalesMinor -= note.totalAmount;
    }
    final resaleable =
        await (_db.select(returnLines).join([
              innerJoin(
                returnNote,
                returnNote.id.equalsExp(returnLines.returnId),
              ),
            ])..where(
              returnScope &
                  returnLines.condition.equals('resaleable') &
                  returnLines.allocatedInventoryValue.isNotNull(),
            ))
            .get();
    for (final row in resaleable) {
      postedCogs -= row.readTable(returnLines).allocatedInventoryValue!;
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
                  revisions.createdAt.isBetweenValues(startDate, endDate) &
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
                  revaluation.createdAt.isBetweenValues(startDate, endDate) &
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
      netSalesRevenue: Money(netSalesMinor - priceCredits),
      costOfGoodsSold: Money(
        postedCogs.isNegative
            ? -StockValuation.toMinorUnits(-postedCogs)
            : StockValuation.toMinorUnits(postedCogs),
      ),
      purchasePriceCostCredit: Money(
        StockValuation.toMinorUnits(soldCostCredit),
      ),
      returnedPurchasePriceCostCredit: Money(
        StockValuation.toMinorUnits(returnedCostCredit),
      ),
      operatingExpenses: Money(expensesMinor),
    );
  });
}

class _ProductAggregation {
  final String productId;
  final String name;
  final String unitName;
  int quantityValue;
  final int quantityScale;
  int revenue;
  int cost;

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
