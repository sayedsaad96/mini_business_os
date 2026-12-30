import '../../../../core/l10n/app_locale_state.dart';
import '../../../../core/time/business_time_zone.dart';
import '../../domain/models/daily_closing_summary.dart';
import '../../domain/models/debts_aging_report.dart';
import '../../domain/models/inventory_valuation_report.dart';
import '../../domain/models/manufacturing_report.dart';
import '../../domain/models/operations_activity_report.dart';
import '../../domain/models/profit_loss_report.dart';
import '../../domain/models/report_filter.dart';
import '../../domain/models/sales_report.dart';

/// RFC-4180 compliant CSV generator with UTF-8 Byte Order Mark (BOM)
/// ensuring full compatibility with Microsoft Excel in Arabic Windows environments.
class CsvExportService {
  static const String utf8Bom = '\uFEFF';

  String _reportDate(DateTime instant, String? zone) => formatLocalizedDate(
    zone == null ? instant : BusinessTimeZone.dateAt(instant, zone),
    separator: '-',
  );

  /// Escapes a cell according to RFC 4180 standards
  String _escape(dynamic value) {
    if (value == null) return '';
    final str = value.toString();
    if (str.contains(',') || str.contains('"') || str.contains('\n') || str.contains('\r')) {
      return '"${str.replaceAll('"', '""')}"';
    }
    return str;
  }

  String _toCsvLine(List<dynamic> cells) {
    return '${cells.map(_escape).join(',')}\r\n';
  }

  void _writeFiltersHeader(StringBuffer buffer, ReportFilter? filter) {
    if (filter == null || !filter.hasActiveFilters) return;
    buffer.write(
      _toCsvLine([
        l10n('الفلاتر المطبقة', 'Applied Filters'),
        filter.describeActiveFilters(isEnglish: AppLocaleState.isEnglish).join(' | '),
      ]),
    );
  }

  /// Exports Daily Closing (Z-Report) to CSV
  String exportDailyClosing(DailyClosingSummary s, {ReportFilter? filter}) {
    final buffer = StringBuffer(utf8Bom);

    buffer.write(_toCsvLine([l10n('تقرير إقفال اليومية', 'Daily Closing Report')]));
    buffer.write(_toCsvLine([l10n('التاريخ', 'Date'), formatLocalizedDate(s.date, separator: '-')]));
    _writeFiltersHeader(buffer, filter);
    buffer.write(_toCsvLine([]));

    buffer.write(_toCsvLine([l10n('البند', 'Item'), l10n('القيمة', 'Value')]));
    buffer.write(_toCsvLine([l10n('إجمالي المبيعات', 'Gross Sales'), s.grossSales.formatted]));
    buffer.write(_toCsvLine([l10n('إجمالي الخصومات', 'Total Discounts'), s.totalDiscounts.formatted]));
    if (s.salePriceCredits.isPositive) {
      buffer.write(_toCsvLine([l10n('تصحيحات أسعار البيع', 'Sale Price Adjustments'), s.salePriceCredits.formatted]));
    }
    if (s.salePriceRefunds.isPositive) {
      buffer.write(_toCsvLine([l10n('المبالغ المردودة من تصحيح الأسعار', 'Sale Price Adjustment Refunds'), s.salePriceRefunds.formatted]));
    }
    if (s.purchasePriceRefunds.isPositive) {
      buffer.write(_toCsvLine([l10n('المسترد من تصحيح أسعار الشراء', 'Purchase Price Adjustment Refunds'), s.purchasePriceRefunds.formatted]));
    }
    buffer.write(_toCsvLine([l10n('صافي المبيعات', 'Net Sales'), s.netSales.formatted]));
    buffer.write(_toCsvLine([l10n('صافي ضريبة المبيعات', 'Net Sales Tax'), s.netTax.formatted]));
    buffer.write(_toCsvLine([l10n('إجمالي المرتجعات', 'Total Refunds'), s.totalRefunds.formatted]));
    buffer.write(_toCsvLine([l10n('عدد فواتير البيع', 'Sales Invoices Count'), s.salesCount]));
    buffer.write(_toCsvLine([l10n('متوسط قيمة الفاتورة عند الإصدار', 'Average Invoice Value at Issue'), s.averageInvoiceValue.formatted]));
    buffer.write(_toCsvLine([]));

    buffer.write(_toCsvLine([l10n('صافي التحصيل المؤكد', 'Net Confirmed Collections'), s.netCollections.formatted]));
    buffer.write(_toCsvLine([]));
    buffer.write(_toCsvLine([l10n('تفصيل دفعات البيع حسب وسيلة الدفع', 'Sales Payments by Method'), l10n('المبلغ', 'Amount')]));
    buffer.write(_toCsvLine([l10n('نقداً', 'Cash'), s.cashSales.formatted]));
    buffer.write(_toCsvLine([l10n('بطاقة بنكية', 'Bank Card'), s.cardSales.formatted]));
    buffer.write(_toCsvLine([l10n('إنستاباي', 'InstaPay'), s.instaPaySales.formatted]));
    buffer.write(_toCsvLine([l10n('محافظ إلكترونية / فودافون كاش', 'E-Wallets / Vodafone Cash'), s.vodafoneCashSales.formatted]));
    buffer.write(_toCsvLine([l10n('مبيعات آجلة (على الحساب)', 'Credit Sales (On Account)'), s.creditSales.formatted]));
    buffer.write(_toCsvLine([]));

    buffer.write(_toCsvLine([l10n('المصروفات ومطابقة الخزينة', 'Expenses & Cash Reconciliation'), l10n('المبلغ', 'Amount')]));
    buffer.write(_toCsvLine([l10n('إجمالي المصروفات التشغيلية', 'Total Operating Expenses'), s.totalExpenses.formatted]));
    buffer.write(_toCsvLine([l10n('عدد سندات الصرف', 'Expense Vouchers Count'), s.expensesCount]));
    buffer.write(_toCsvLine([l10n('رصيد فتح الخزينة', 'Opening Cash Balance'), s.openingCash.formatted]));
    buffer.write(_toCsvLine([l10n('النقدية المتوقعة بالدرج', 'Expected Drawer Cash'), s.expectedCash.formatted]));
    buffer.write(_toCsvLine([l10n('النقدية الفعلية عند الإغلاق', 'Actual Closing Cash'), s.actualCash.formatted]));
    buffer.write(_toCsvLine([l10n('عجز / زيادة النقدية', 'Cash Variance'), s.cashVariance.formatted]));
    buffer.write(_toCsvLine([]));

    buffer.write(_toCsvLine([l10n('مؤشرات الربحية', 'Profitability Metrics'), l10n('المبلغ', 'Amount')]));
    buffer.write(_toCsvLine([
      s.hasEstimatedCosts
          ? l10n('تكلفة البضاعة المباعة (تقديرية)', 'Cost of Goods Sold (Estimated)')
          : l10n('تكلفة البضاعة المباعة', 'Cost of Goods Sold'),
      s.estimatedCostOfGoods.formatted,
    ]));
    buffer.write(_toCsvLine([l10n('مجمل الربح', 'Gross Profit'), s.estimatedGrossProfit.formatted]));
    buffer.write(_toCsvLine([l10n('صافي الربح بعد المصروفات', 'Net Profit After Expenses'), s.netProfitAfterExpenses.formatted]));

    return buffer.toString();
  }

  /// Exports Sales Report to CSV
  String exportSalesReport(SalesReport report, {ReportFilter? filter}) {
    final buffer = StringBuffer(utf8Bom);

    buffer.write(_toCsvLine([l10n('تقرير المبيعات والمنتجات', 'Sales & Products Report')]));
    buffer.write(_toCsvLine([
      l10n('الفترة من', 'From'),
      _reportDate(report.startDate, report.businessTimeZoneId),
      l10n('إلى', 'To'),
      _reportDate(report.endDate.subtract(const Duration(microseconds: 1)), report.businessTimeZoneId),
    ]));
    _writeFiltersHeader(buffer, filter);
    buffer.write(_toCsvLine([]));

    buffer.write(_toCsvLine([l10n('المؤشر', 'Metric'), l10n('القيمة', 'Value')]));
    buffer.write(_toCsvLine([l10n('إجمالي المبيعات', 'Gross Sales'), report.grossSales.formatted]));
    buffer.write(_toCsvLine([l10n('إجمالي الخصومات', 'Total Discounts'), report.totalDiscounts.formatted]));
    if (report.salePriceCredits.isPositive) {
      buffer.write(_toCsvLine([l10n('تصحيحات أسعار البيع', 'Sale Price Adjustments'), report.salePriceCredits.formatted]));
    }
    buffer.write(_toCsvLine([l10n('صافي المبيعات', 'Net Sales'), report.netSales.formatted]));
    buffer.write(_toCsvLine([l10n('صافي ضريبة المبيعات', 'Net Sales Tax'), report.netTax.formatted]));
    buffer.write(_toCsvLine([l10n('إجمالي المرتجعات', 'Total Refunds'), report.totalRefunds.formatted]));
    buffer.write(_toCsvLine([l10n('عدد الفواتير', 'Invoices Count'), report.invoicesCount]));
    buffer.write(_toCsvLine([l10n('متوسط الفاتورة عند الإصدار', 'Average Invoice at Issue'), report.averageInvoiceValue.formatted]));
    buffer.write(_toCsvLine([]));

    buffer.write(_toCsvLine([l10n('المنتجات الأكثر مبيعاً', 'Top Selling Products')]));
    buffer.write(_toCsvLine([
      l10n('اسم المنتج', 'Product Name'),
      l10n('الوحدة', 'Unit'),
      l10n('الكمية المباعة', 'Quantity Sold'),
      l10n('إجمالي المبيعات', 'Total Revenue'),
      l10n('الربح التقديري', 'Estimated Profit'),
    ]));
    for (final item in report.topProducts) {
      buffer.write(_toCsvLine([
        item.productName,
        item.unitName,
        item.quantitySold.toDisplayString(),
        item.totalRevenue.formatted,
        item.estimatedProfit.formatted,
      ]));
    }
    buffer.write(_toCsvLine([]));

    buffer.write(_toCsvLine([l10n('المبيعات حسب التصنيف', 'Sales by Category')]));
    buffer.write(_toCsvLine([
      l10n('التصنيف', 'Category'),
      l10n('عدد الأصناف المباعة', 'Items Sold'),
      l10n('إجمالي المبيعات', 'Total Revenue'),
    ]));
    for (final cat in report.salesByCategory) {
      buffer.write(_toCsvLine([cat.categoryName, cat.itemsCount, cat.totalRevenue.formatted]));
    }
    buffer.write(_toCsvLine([]));

    buffer.write(_toCsvLine([l10n('أداء الموظفين والكاشير', 'Staff & Cashier Performance')]));
    buffer.write(_toCsvLine([
      l10n('اسم الموظف', 'Staff Name'),
      l10n('عدد الفواتير', 'Invoices Count'),
      l10n('إجمالي المبيعات', 'Total Revenue'),
    ]));
    for (final staff in report.salesByStaff) {
      buffer.write(_toCsvLine([staff.staffName, staff.invoicesCount, staff.totalRevenue.formatted]));
    }

    return buffer.toString();
  }

  String exportProfitLoss(ProfitLossReport report, {ReportFilter? filter}) {
    final buffer = StringBuffer(utf8Bom)
      ..write(_toCsvLine([l10n('تقرير الأرباح والخسائر', 'Profit & Loss Report')]))
      ..write(_toCsvLine([
        l10n('الفترة من', 'From'),
        _reportDate(report.startDate, report.businessTimeZoneId),
        l10n('إلى', 'To'),
        _reportDate(report.endDate.subtract(const Duration(microseconds: 1)), report.businessTimeZoneId),
      ]));
    _writeFiltersHeader(buffer, filter);
    buffer
      ..write(_toCsvLine([l10n('البند', 'Item'), l10n('القيمة', 'Value')]))
      ..write(_toCsvLine([l10n('صافي إيراد المبيعات', 'Net Sales Revenue'), report.netSalesRevenue.formatted]))
      ..write(_toCsvLine([l10n('صافي ضريبة المبيعات', 'Net Sales Tax'), report.netTax.formatted]))
      ..write(_toCsvLine([
        report.hasEstimatedCosts
            ? l10n('تكلفة البضاعة المباعة (تقديرية)', 'Cost of Goods Sold (Estimated)')
            : l10n('تكلفة البضاعة المباعة', 'Cost of Goods Sold'),
        report.costOfGoodsSold.formatted,
      ]));
    if (report.purchasePriceCostCredit.isPositive) {
      buffer.write(_toCsvLine([l10n('تخفيض تكلفة البضاعة المباعة', 'Cost of Goods Sold Reduction'), report.purchasePriceCostCredit.formatted]));
    }
    if (report.returnedPurchasePriceCostCredit.isPositive) {
      buffer.write(_toCsvLine([l10n('تسوية تخفيض التكلفة للبضاعة المرتجعة', 'Returned Goods Cost Credit Adjustment'), report.returnedPurchasePriceCostCredit.formatted]));
    }
    buffer
      ..write(_toCsvLine([l10n('مجمل الربح', 'Gross Profit'), report.grossProfit.formatted]))
      ..write(_toCsvLine([l10n('المصروفات التشغيلية', 'Operating Expenses'), report.operatingExpenses.formatted]))
      ..write(_toCsvLine([l10n('صافي الربح', 'Net Profit'), report.netProfit.formatted]));
    return buffer.toString();
  }

  /// Exports Inventory Valuation Report to CSV
  String exportInventoryValuation(
    InventoryValuationReport report, {
    ReportFilter? filter,
  }) {
    final buffer = StringBuffer(utf8Bom);

    buffer.write(_toCsvLine([l10n('تقرير تقييم المخزون والنواقص', 'Inventory Valuation & Low Stock Report')]));
    buffer.write(_toCsvLine([l10n('تاريخ التقرير', 'Report Date'), formatLocalizedDateTime24(DateTime.now(), dateSeparator: '-')]));
    _writeFiltersHeader(buffer, filter);
    buffer.write(_toCsvLine([]));

    buffer.write(_toCsvLine([l10n('المؤشر', 'Metric'), l10n('القيمة', 'Value')]));
    buffer.write(_toCsvLine([l10n('إجمالي قيمة المخزون بسعر التكلفة', 'Total Inventory Value at Cost'), report.totalCostValue.formatted]));
    buffer.write(_toCsvLine([l10n('إجمالي قيمة المخزون بسعر البيع', 'Total Inventory Value at Retail'), report.totalRetailValue.formatted]));
    buffer.write(_toCsvLine([l10n('إجمالي الربح المتوقع عند البيع', 'Potential Gross Profit'), report.potentialGrossProfit.formatted]));
    buffer.write(_toCsvLine([l10n('عدد الأصناف المسجلة', 'Registered Products Count'), report.totalUniqueProducts]));
    buffer.write(_toCsvLine([l10n('أصناف تحت حد الطلب (نواقص)', 'Low Stock Items'), report.lowStockCount]));
    buffer.write(_toCsvLine([l10n('أصناف نفدت بالكامل', 'Out of Stock Items'), report.outOfStockCount]));
    buffer.write(_toCsvLine([]));

    buffer.write(_toCsvLine([l10n('قائمة الأصناف الناقصة وحد الطلب', 'Low Stock & Reorder List')]));
    buffer.write(_toCsvLine([
      l10n('اسم المنتج', 'Product Name'),
      l10n('الرصيد الحالي', 'Current Stock'),
      l10n('حد الطلب', 'Reorder Level'),
      l10n('الوحدة', 'Unit'),
      l10n('سعر التكلفة', 'Cost Price'),
      l10n('سعر البيع', 'Selling Price'),
      l10n('الحالة', 'Status'),
    ]));
    for (final item in report.lowStockItems) {
      buffer.write(_toCsvLine([
        item.name,
        item.currentStock.toDisplayString(),
        item.reorderLevel.toDisplayString(),
        item.unitName,
        item.costPrice.formatted,
        item.retailPrice.formatted,
        item.isOutOfStock
            ? l10n('نفد بالكامل', 'Out of Stock')
            : l10n('منخفض (نواقص)', 'Low Stock'),
      ]));
    }

    return buffer.toString();
  }

  /// Exports Debts Aging Report to CSV
  String exportDebtsAging(DebtsAgingReport report, {ReportFilter? filter}) {
    final buffer = StringBuffer(utf8Bom);

    buffer.write(_toCsvLine([l10n('تقرير الديون والآجل وأعمار الحسابات', 'Debts & Receivables Aging Report')]));
    if (report.asOf case final date?) {
      buffer.write(_toCsvLine([l10n('تاريخ التقرير', 'Report Date'), formatLocalizedDateTime24(date, dateSeparator: '-')]));
    }
    _writeFiltersHeader(buffer, filter);
    buffer.write(_toCsvLine([]));

    buffer.write(_toCsvLine([l10n('المؤشر', 'Metric'), l10n('المبلغ', 'Amount')]));
    buffer.write(_toCsvLine([l10n('إجمالي ديون العملاء (مستحقات لنا)', 'Total Customer Receivables'), report.totalCustomerReceivables.formatted]));
    buffer.write(_toCsvLine([l10n('إجمالي مستحقات الموردين (التزامات علينا)', 'Total Supplier Payables'), report.totalSupplierPayables.formatted]));
    buffer.write(_toCsvLine([l10n('أرصدة دائنة للعملاء', 'Customer Credits'), report.customerCredits.formatted]));
    buffer.write(_toCsvLine([l10n('دفعات مقدّمة للموردين', 'Supplier Advances'), report.supplierAdvances.formatted]));
    buffer.write(_toCsvLine([l10n('مستحقة أو متأخرة (0 - 30 يوماً)', 'Due or Overdue (0 - 30 days)'), report.receivables0To30.formatted]));
    buffer.write(_toCsvLine([l10n('متأخرة (31 - 60 يوماً)', 'Overdue (31 - 60 days)'), report.receivables31To60.formatted]));
    buffer.write(_toCsvLine([l10n('متأخرة (+60 يوماً)', 'Overdue (60+ days)'), report.receivables60Plus.formatted]));
    buffer.write(_toCsvLine([l10n('أقساط لم يحل موعدها', 'Not Yet Due Installments'), report.receivablesNotDue.formatted]));
    buffer.write(_toCsvLine([l10n('ديون بلا موعد استحقاق مؤكد', 'Debts Without Verified Due Date'), report.receivablesWithoutVerifiedDueDate.formatted]));
    buffer.write(_toCsvLine([]));

    buffer.write(_toCsvLine([l10n('أعلى العملاء مديونية', 'Top Debtor Customers')]));
    buffer.write(_toCsvLine([
      l10n('اسم العميل', 'Customer Name'),
      l10n('رقم الهاتف', 'Phone'),
      l10n('الرصيد المدين', 'Debit Balance'),
      l10n('آخر حركة', 'Last Activity'),
      l10n('المدة باليوم', 'Days Elapsed'),
    ]));
    for (final c in report.topDebtorCustomers) {
      buffer.write(_toCsvLine([
        c.name,
        c.phone ?? '-',
        c.balance.formatted,
        c.lastTransactionDate != null ? formatLocalizedDate(c.lastTransactionDate!, separator: '-') : '-',
        c.daysSinceLastTransaction,
      ]));
    }
    buffer.write(_toCsvLine([]));

    buffer.write(_toCsvLine([l10n('أعلى مستحقات الموردين', 'Top Creditor Suppliers')]));
    buffer.write(_toCsvLine([
      l10n('اسم المورد', 'Supplier Name'),
      l10n('رقم الهاتف', 'Phone'),
      l10n('المبلغ المستحق', 'Amount Due'),
      l10n('آخر حركة', 'Last Activity'),
      l10n('المدة باليوم', 'Days Elapsed'),
    ]));
    for (final s in report.topCreditorSuppliers) {
      buffer.write(_toCsvLine([
        s.name,
        s.phone ?? '-',
        s.balance.formatted,
        s.lastTransactionDate != null ? formatLocalizedDate(s.lastTransactionDate!, separator: '-') : '-',
        s.daysSinceLastTransaction,
      ]));
    }

    return buffer.toString();
  }

  /// Exports Operations, Stock Movements, Treasury, Cheques, Shifts, and Approvals to CSV.
  String exportOperationsReport(
    OperationsActivityReport report, {
    ReportFilter? filter,
  }) {
    final en = AppLocaleState.isEnglish;
    final buffer = StringBuffer(utf8Bom);
    buffer.write(_toCsvLine([l10n('تقرير العمليات والخزينة والمخزون', 'Operations, Treasury & Inventory Report')]));
    buffer.write(_toCsvLine([
      l10n('الفترة من', 'From'),
      _reportDate(report.startDate, report.businessTimeZoneId),
      l10n('إلى', 'To'),
      _reportDate(
        report.endDate.subtract(const Duration(microseconds: 1)),
        report.businessTimeZoneId,
      ),
    ]));
    _writeFiltersHeader(buffer, filter);
    buffer.write(_toCsvLine([]));

    buffer.write(_toCsvLine([l10n('مؤشرات التشغيل', 'Operations Metrics'), l10n('القيمة', 'Value')]));
    buffer.write(_toCsvLine([l10n('عمليات الجرد', 'Stock Counts'), report.stockCountsCount]));
    buffer.write(_toCsvLine([l10n('حركات التالف', 'Damaged Movements'), report.damagedCount]));
    buffer.write(_toCsvLine([l10n('التسويات المخزنية', 'Stock Adjustments'), report.adjustmentsCount]));
    buffer.write(_toCsvLine([l10n('الورديات المفتوحة', 'Open Shifts'), report.openShiftsCount]));
    buffer.write(_toCsvLine([l10n('الورديات المغلقة', 'Closed Shifts'), report.closedShiftsCount]));
    buffer.write(_toCsvLine([l10n('إجمالي فارق جرد الورديات', 'Total Shift Variance'), report.totalShiftVariance.formatted]));
    buffer.write(_toCsvLine([l10n('الموافقات المعلقة', 'Pending Approvals'), report.pendingApprovalsCount]));
    buffer.write(_toCsvLine([l10n('الموافقات المقبولة', 'Approved Approvals'), report.approvedApprovalsCount]));
    buffer.write(_toCsvLine([l10n('الموافقات المرفوضة', 'Rejected Approvals'), report.rejectedApprovalsCount]));
    buffer.write(_toCsvLine([]));

    buffer.write(_toCsvLine([
      l10n('حركة المخزون حسب النوع', 'Stock Movement by Type'),
      l10n('العدد', 'Count'),
      l10n('الكمية', 'Quantity'),
      l10n('القيمة', 'Value'),
    ]));
    for (final m in report.stockMovements) {
      buffer.write(_toCsvLine([
        m.localizedLabel(en),
        m.count,
        m.totalQuantity.toDisplayString(),
        m.totalValue.formatted,
      ]));
    }
    buffer.write(_toCsvLine([]));

    buffer.write(_toCsvLine([
      l10n('الحسابات والخزائن', 'Accounts & Cashboxes'),
      l10n('النوع', 'Type'),
      l10n('الرصيد', 'Balance'),
    ]));
    for (final acc in report.accounts) {
      buffer.write(_toCsvLine([acc.name, acc.localizedType(en), acc.balance.formatted]));
    }
    buffer.write(_toCsvLine([]));

    buffer.write(_toCsvLine([
      l10n('حالة الشيكات', 'Cheque Status'),
      l10n('العدد', 'Count'),
      l10n('الإجمالي', 'Total'),
    ]));
    for (final ch in report.cheques) {
      buffer.write(_toCsvLine([ch.localizedStatus(en), ch.count, ch.totalAmount.formatted]));
    }
    return buffer.toString();
  }

  /// Exports Manufacturing & Production Report to CSV.
  String exportManufacturingReport(
    ManufacturingReport report, {
    ReportFilter? filter,
  }) {
    final en = AppLocaleState.isEnglish;
    final buffer = StringBuffer(utf8Bom);
    buffer.write(_toCsvLine([l10n('تقرير التصنيع والإنتاج', 'Manufacturing & Production Report')]));
    buffer.write(_toCsvLine([
      l10n('الفترة من', 'From'),
      _reportDate(report.startDate, report.businessTimeZoneId),
      l10n('إلى', 'To'),
      _reportDate(
        report.endDate.subtract(const Duration(microseconds: 1)),
        report.businessTimeZoneId,
      ),
    ]));
    _writeFiltersHeader(buffer, filter);
    buffer.write(_toCsvLine([]));

    buffer.write(_toCsvLine([l10n('المؤشر', 'Metric'), l10n('القيمة', 'Value')]));
    buffer.write(_toCsvLine([l10n('إجمالي أوامر التشغيل', 'Total Work Orders'), report.totalOrdersCount]));
    buffer.write(_toCsvLine([l10n('مسودة', 'Draft'), report.draftOrdersCount]));
    buffer.write(_toCsvLine([l10n('قيد التشغيل', 'In Progress'), report.inProgressOrdersCount]));
    buffer.write(_toCsvLine([l10n('مكتمل', 'Completed'), report.completedOrdersCount]));
    buffer.write(_toCsvLine([l10n('ملغي', 'Cancelled'), report.cancelledOrdersCount]));
    buffer.write(_toCsvLine([l10n('تكلفة الخامات', 'Materials Cost'), report.totalMaterialCost.formatted]));
    buffer.write(_toCsvLine([l10n('التكاليف الصناعية', 'Overhead Cost'), report.totalOverheadCost.formatted]));
    buffer.write(_toCsvLine([l10n('إجمالي تكلفة الإنتاج', 'Total Production Cost'), report.totalProductionCost.formatted]));
    buffer.write(_toCsvLine([l10n('تحت التشغيل (WIP)', 'WIP Value'), report.wipInventoryValue.formatted]));
    buffer.write(_toCsvLine([l10n('نسبة الجودة (%)', 'Yield (%)'), report.overallYieldPercent.toStringAsFixed(1)]));
    buffer.write(_toCsvLine([]));

    buffer.write(_toCsvLine([
      l10n('رقم الأمر', 'Order #'),
      l10n('المنتج', 'Product'),
      l10n('الحالة', 'Status'),
      l10n('الكمية المخططة', 'Planned Qty'),
      l10n('الكمية المنتجة', 'Produced Qty'),
      l10n('الهالك', 'Scrap Qty'),
      l10n('تكلفة الخامات', 'Materials Cost'),
      l10n('التكاليف الصناعية', 'Overhead Cost'),
      l10n('إجمالي التكلفة', 'Total Cost'),
      l10n('تكلفة الوحدة', 'Unit Cost'),
    ]));
    for (final o in report.orders) {
      buffer.write(_toCsvLine([
        o.orderNumber,
        o.outputProductName,
        o.status.localizedName(en),
        o.plannedQuantity.toDisplayString(),
        o.producedQuantity.toDisplayString(),
        o.scrapQuantity.toDisplayString(),
        o.materialCost.formatted,
        o.overheadCost.formatted,
        o.totalCost.formatted,
        o.unitCost.formatted,
      ]));
    }
    buffer.write(_toCsvLine([]));

    buffer.write(_toCsvLine([
      l10n('أكثر الخامات استهلاكاً', 'Top Consumed Materials'),
      l10n('الكمية الصافية', 'Net Consumed'),
      l10n('الوحدة', 'Unit'),
      l10n('إجمالي التكلفة', 'Total Cost'),
    ]));
    for (final m in report.topMaterialsConsumed) {
      buffer.write(_toCsvLine([
        m.materialProductName,
        m.netConsumedQuantity.toDisplayString(),
        m.unitSymbol,
        m.totalCost.formatted,
      ]));
    }
    buffer.write(_toCsvLine([]));

    buffer.write(_toCsvLine([
      l10n('توزيع التكاليف الصناعية', 'Overhead Breakdown'),
      l10n('العدد', 'Count'),
      l10n('الإجمالي', 'Total'),
    ]));
    for (final oh in report.overheadBreakdown) {
      buffer.write(_toCsvLine([
        oh.costType.localizedName(en),
        oh.count,
        oh.totalAmount.formatted,
      ]));
    }
    return buffer.toString();
  }
}
