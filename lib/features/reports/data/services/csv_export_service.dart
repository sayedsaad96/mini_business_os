import 'package:intl/intl.dart';
import '../../../../core/time/business_time_zone.dart';
import '../../domain/models/daily_closing_summary.dart';
import '../../domain/models/debts_aging_report.dart';
import '../../domain/models/inventory_valuation_report.dart';
import '../../domain/models/operations_activity_report.dart';
import '../../domain/models/profit_loss_report.dart';
import '../../domain/models/report_filter.dart';
import '../../domain/models/sales_report.dart';

/// RFC-4180 compliant CSV generator with UTF-8 Byte Order Mark (BOM)
/// ensuring full compatibility with Microsoft Excel in Arabic Windows environments.
class CsvExportService {
  static const String utf8Bom = '\uFEFF';

  final DateFormat _dateFormatter = DateFormat('yyyy-MM-dd');
  final DateFormat _dateTimeFormatter = DateFormat('yyyy-MM-dd HH:mm');

  String _reportDate(DateTime instant, String? zone) =>
      _dateFormatter.format(
        zone == null ? instant : BusinessTimeZone.dateAt(instant, zone),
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
      _toCsvLine(['الفلاتر المطبقة', filter.describeActiveFilters().join(' | ')]),
    );
  }

  /// Exports Daily Closing (Z-Report) to CSV
  String exportDailyClosing(DailyClosingSummary s, {ReportFilter? filter}) {
    final buffer = StringBuffer(utf8Bom);

    buffer.write(_toCsvLine(['تقرير إقفال اليومية (Z-Report)']));
    buffer.write(_toCsvLine(['التاريخ', _dateFormatter.format(s.date)]));
    _writeFiltersHeader(buffer, filter);
    buffer.write(_toCsvLine([]));

    buffer.write(_toCsvLine(['البند', 'القيمة']));
    buffer.write(_toCsvLine(['إجمالي المبيعات (Gross)', s.grossSales.formatted]));
    buffer.write(_toCsvLine(['إجمالي الخصومات', s.totalDiscounts.formatted]));
    if (s.salePriceCredits.isPositive) {
      buffer.write(_toCsvLine(['تصحيحات أسعار البيع', s.salePriceCredits.formatted]));
    }
    if (s.salePriceRefunds.isPositive) {
      buffer.write(_toCsvLine(['المبالغ المردودة من تصحيح الأسعار', s.salePriceRefunds.formatted]));
    }
    if (s.purchasePriceRefunds.isPositive) {
      buffer.write(_toCsvLine(['المسترد من تصحيح أسعار الشراء', s.purchasePriceRefunds.formatted]));
    }
    buffer.write(_toCsvLine(['صافي المبيعات (Net)', s.netSales.formatted]));
    buffer.write(_toCsvLine(['صافي ضريبة المبيعات', s.netTax.formatted]));
    buffer.write(_toCsvLine(['إجمالي المرتجعات', s.totalRefunds.formatted]));
    buffer.write(_toCsvLine(['عدد فواتير البيع', s.salesCount]));
    buffer.write(_toCsvLine(['متوسط قيمة الفاتورة عند الإصدار', s.averageInvoiceValue.formatted]));
    buffer.write(_toCsvLine([]));

    buffer.write(_toCsvLine(['صافي التحصيل المؤكد', s.netCollections.formatted]));
    buffer.write(_toCsvLine([]));
    buffer.write(_toCsvLine(['تفصيل دفعات البيع حسب وسيلة الدفع', 'المبلغ']));
    buffer.write(_toCsvLine(['نقداً (كاش)', s.cashSales.formatted]));
    buffer.write(_toCsvLine(['بطاقة بنكية', s.cardSales.formatted]));
    buffer.write(_toCsvLine(['انستاباي (InstaPay)', s.instaPaySales.formatted]));
    buffer.write(_toCsvLine(['محافظ إلكترونية / فودافون كاش', s.vodafoneCashSales.formatted]));
    buffer.write(_toCsvLine(['مبيعات آجلة (على الحساب)', s.creditSales.formatted]));
    buffer.write(_toCsvLine([]));

    buffer.write(_toCsvLine(['المصروفات ومطابقة الخزينة', 'المبلغ']));
    buffer.write(_toCsvLine(['إجمالي المصروفات التشغيلية', s.totalExpenses.formatted]));
    buffer.write(_toCsvLine(['عدد سندات الصرف', s.expensesCount]));
    buffer.write(_toCsvLine(['رصيد فتح الخزينة', s.openingCash.formatted]));
    buffer.write(_toCsvLine(['النقدية المتوقعة بالدرج', s.expectedCash.formatted]));
    buffer.write(_toCsvLine(['النقدية الفعلية عند الإغلاق', s.actualCash.formatted]));
    buffer.write(_toCsvLine(['عجز / زيادة النقدية', s.cashVariance.formatted]));
    buffer.write(_toCsvLine([]));

    buffer.write(_toCsvLine(['مؤشرات الربحية', 'المبلغ']));
    buffer.write(_toCsvLine([
      s.hasEstimatedCosts ? 'تكلفة البضاعة المباعة (تقديرية)' : 'تكلفة البضاعة المباعة',
      s.estimatedCostOfGoods.formatted,
    ]));
    buffer.write(_toCsvLine(['مجمل الربح', s.estimatedGrossProfit.formatted]));
    buffer.write(_toCsvLine(['صافي الربح بعد المصروفات (Net Profit)', s.netProfitAfterExpenses.formatted]));

    return buffer.toString();
  }

  /// Exports Sales Report to CSV
  String exportSalesReport(SalesReport report, {ReportFilter? filter}) {
    final buffer = StringBuffer(utf8Bom);

    buffer.write(_toCsvLine(['تقرير المبيعات والمنتجات']));
    buffer.write(_toCsvLine([
      'الفترة من',
      _reportDate(report.startDate, report.businessTimeZoneId),
      'إلى',
      _reportDate(report.endDate.subtract(const Duration(microseconds: 1)), report.businessTimeZoneId),
    ]));
    _writeFiltersHeader(buffer, filter);
    buffer.write(_toCsvLine([]));

    buffer.write(_toCsvLine(['المؤشر', 'القيمة']));
    buffer.write(_toCsvLine(['إجمالي المبيعات', report.grossSales.formatted]));
    buffer.write(_toCsvLine(['إجمالي الخصومات', report.totalDiscounts.formatted]));
    if (report.salePriceCredits.isPositive) {
      buffer.write(_toCsvLine(['تصحيحات أسعار البيع', report.salePriceCredits.formatted]));
    }
    buffer.write(_toCsvLine(['صافي المبيعات', report.netSales.formatted]));
    buffer.write(_toCsvLine(['صافي ضريبة المبيعات', report.netTax.formatted]));
    buffer.write(_toCsvLine(['إجمالي المرتجعات', report.totalRefunds.formatted]));
    buffer.write(_toCsvLine(['عدد الفواتير', report.invoicesCount]));
    buffer.write(_toCsvLine(['متوسط الفاتورة عند الإصدار', report.averageInvoiceValue.formatted]));
    buffer.write(_toCsvLine([]));

    buffer.write(_toCsvLine(['المنتجات الأكثر مبيعاً']));
    buffer.write(_toCsvLine(['اسم المنتج', 'الوحدة', 'الكمية المباعة', 'إجمالي المبيعات', 'الربح التقديري']));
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

    buffer.write(_toCsvLine(['المبيعات حسب التصنيف']));
    buffer.write(_toCsvLine(['التصنيف', 'عدد الأصناف المباعة', 'إجمالي المبيعات']));
    for (final cat in report.salesByCategory) {
      buffer.write(_toCsvLine([cat.categoryName, cat.itemsCount, cat.totalRevenue.formatted]));
    }
    buffer.write(_toCsvLine([]));

    buffer.write(_toCsvLine(['أداء الموظفين والكاشير']));
    buffer.write(_toCsvLine(['اسم الموظف', 'عدد الفواتير', 'إجمالي المبيعات']));
    for (final staff in report.salesByStaff) {
      buffer.write(_toCsvLine([staff.staffName, staff.invoicesCount, staff.totalRevenue.formatted]));
    }

    return buffer.toString();
  }

  String exportProfitLoss(ProfitLossReport report, {ReportFilter? filter}) {
    final buffer = StringBuffer(utf8Bom)
      ..write(_toCsvLine(['تقرير الأرباح والخسائر']))
      ..write(_toCsvLine([
        'الفترة من',
        _reportDate(report.startDate, report.businessTimeZoneId),
        'إلى',
        _reportDate(report.endDate.subtract(const Duration(microseconds: 1)), report.businessTimeZoneId),
      ]));
    _writeFiltersHeader(buffer, filter);
    buffer
      ..write(_toCsvLine(['البند', 'القيمة']))
      ..write(_toCsvLine(['صافي إيراد المبيعات', report.netSalesRevenue.formatted]))
      ..write(_toCsvLine(['صافي ضريبة المبيعات', report.netTax.formatted]))
      ..write(_toCsvLine([
        report.hasEstimatedCosts ? 'تكلفة البضاعة المباعة (تقديرية)' : 'تكلفة البضاعة المباعة',
        report.costOfGoodsSold.formatted,
      ]));
    if (report.purchasePriceCostCredit.isPositive) {
      buffer.write(_toCsvLine(['تخفيض تكلفة البضاعة المباعة', report.purchasePriceCostCredit.formatted]));
    }
    if (report.returnedPurchasePriceCostCredit.isPositive) {
      buffer.write(_toCsvLine(['تسوية تخفيض التكلفة للبضاعة المرتجعة', report.returnedPurchasePriceCostCredit.formatted]));
    }
    buffer
      ..write(_toCsvLine(['مجمل الربح', report.grossProfit.formatted]))
      ..write(_toCsvLine(['المصروفات التشغيلية', report.operatingExpenses.formatted]))
      ..write(_toCsvLine(['صافي الربح', report.netProfit.formatted]));
    return buffer.toString();
  }

  /// Exports Inventory Valuation Report to CSV
  String exportInventoryValuation(
    InventoryValuationReport report, {
    ReportFilter? filter,
  }) {
    final buffer = StringBuffer(utf8Bom);

    buffer.write(_toCsvLine(['تقرير تقييم المخزون والنواقص']));
    buffer.write(_toCsvLine(['تاريخ التقرير', _dateTimeFormatter.format(DateTime.now())]));
    _writeFiltersHeader(buffer, filter);
    buffer.write(_toCsvLine([]));

    buffer.write(_toCsvLine(['المؤشر', 'القيمة']));
    buffer.write(_toCsvLine(['إجمالي قيمة المخزون بسعر التكلفة', report.totalCostValue.formatted]));
    buffer.write(_toCsvLine(['إجمالي قيمة المخزون بسعر البيع', report.totalRetailValue.formatted]));
    buffer.write(_toCsvLine(['إجمالي الربح المتوقع عند البيع', report.potentialGrossProfit.formatted]));
    buffer.write(_toCsvLine(['عدد الأصناف المسجلة', report.totalUniqueProducts]));
    buffer.write(_toCsvLine(['أصناف تحت حد الطلب (نواقص)', report.lowStockCount]));
    buffer.write(_toCsvLine(['أصناف نفدت بالكامل', report.outOfStockCount]));
    buffer.write(_toCsvLine([]));

    buffer.write(_toCsvLine(['قائمة الأصناف الناقصة وحد الطلب']));
    buffer.write(_toCsvLine([
      'اسم المنتج',
      'الرصيد الحالي',
      'حد الطلب',
      'الوحدة',
      'سعر التكلفة',
      'سعر البيع',
      'الحالة',
    ]));
    for (final item in report.lowStockItems) {
      buffer.write(_toCsvLine([
        item.name,
        item.currentStock.toDisplayString(),
        item.reorderLevel.toDisplayString(),
        item.unitName,
        item.costPrice.formatted,
        item.retailPrice.formatted,
        item.isOutOfStock ? 'نفد بالكامل' : 'منخفض (نواقص)',
      ]));
    }

    return buffer.toString();
  }

  /// Exports Debts Aging Report to CSV
  String exportDebtsAging(DebtsAgingReport report, {ReportFilter? filter}) {
    final buffer = StringBuffer(utf8Bom);

    buffer.write(_toCsvLine(['تقرير الديون والآجل وأعمار الحسابات']));
    if (report.asOf case final date?) {
      buffer.write(_toCsvLine(['تاريخ التقرير', _dateTimeFormatter.format(date)]));
    }
    _writeFiltersHeader(buffer, filter);
    buffer.write(_toCsvLine([]));

    buffer.write(_toCsvLine(['المؤشر', 'المبلغ']));
    buffer.write(_toCsvLine(['إجمالي ديون العملاء (مستحقات لنا)', report.totalCustomerReceivables.formatted]));
    buffer.write(_toCsvLine(['إجمالي مستحقات الموردين (التزامات علينا)', report.totalSupplierPayables.formatted]));
    buffer.write(_toCsvLine(['أرصدة دائنة للعملاء', report.customerCredits.formatted]));
    buffer.write(_toCsvLine(['دفعات مقدّمة للموردين', report.supplierAdvances.formatted]));
    buffer.write(_toCsvLine(['مستحقة أو متأخرة (0 - 30 يوماً)', report.receivables0To30.formatted]));
    buffer.write(_toCsvLine(['متأخرة (31 - 60 يوماً)', report.receivables31To60.formatted]));
    buffer.write(_toCsvLine(['متأخرة (+60 يوماً)', report.receivables60Plus.formatted]));
    buffer.write(_toCsvLine(['أقساط لم يحل موعدها', report.receivablesNotDue.formatted]));
    buffer.write(_toCsvLine(['ديون بلا موعد استحقاق مؤكد', report.receivablesWithoutVerifiedDueDate.formatted]));
    buffer.write(_toCsvLine([]));

    buffer.write(_toCsvLine(['أعلى العملاء مديونية']));
    buffer.write(_toCsvLine(['اسم العميل', 'رقم الهاتف', 'الرصيد المدين', 'آخر حركة', 'المدة باليوم']));
    for (final c in report.topDebtorCustomers) {
      buffer.write(_toCsvLine([
        c.name,
        c.phone ?? '-',
        c.balance.formatted,
        c.lastTransactionDate != null ? _dateFormatter.format(c.lastTransactionDate!) : '-',
        c.daysSinceLastTransaction,
      ]));
    }
    buffer.write(_toCsvLine([]));

    buffer.write(_toCsvLine(['أعلى مستحقات الموردين']));
    buffer.write(_toCsvLine(['اسم المورد', 'رقم الهاتف', 'المبلغ المستحق', 'آخر حركة', 'المدة باليوم']));
    for (final s in report.topCreditorSuppliers) {
      buffer.write(_toCsvLine([
        s.name,
        s.phone ?? '-',
        s.balance.formatted,
        s.lastTransactionDate != null ? _dateFormatter.format(s.lastTransactionDate!) : '-',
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
    final buffer = StringBuffer(utf8Bom);
    buffer.write(_toCsvLine(['تقرير العمليات والخزينة والمخزون']));
    buffer.write(_toCsvLine([
      'الفترة من',
      _reportDate(report.startDate, report.businessTimeZoneId),
      'إلى',
      _reportDate(
        report.endDate.subtract(const Duration(microseconds: 1)),
        report.businessTimeZoneId,
      ),
    ]));
    _writeFiltersHeader(buffer, filter);
    buffer.write(_toCsvLine([]));

    buffer.write(_toCsvLine(['مؤشرات التشغيل', 'القيمة']));
    buffer.write(_toCsvLine(['عمليات الجرد', report.stockCountsCount]));
    buffer.write(_toCsvLine(['حركات التالف', report.damagedCount]));
    buffer.write(_toCsvLine(['التسويات المخزنية', report.adjustmentsCount]));
    buffer.write(_toCsvLine(['الورديات المفتوحة', report.openShiftsCount]));
    buffer.write(_toCsvLine(['الورديات المغلقة', report.closedShiftsCount]));
    buffer.write(_toCsvLine(['إجمالي فارق جرد الورديات', report.totalShiftVariance.formatted]));
    buffer.write(_toCsvLine(['الموافقات المعلقة', report.pendingApprovalsCount]));
    buffer.write(_toCsvLine(['الموافقات المقبولة', report.approvedApprovalsCount]));
    buffer.write(_toCsvLine(['الموافقات المرفوضة', report.rejectedApprovalsCount]));
    buffer.write(_toCsvLine([]));

    buffer.write(_toCsvLine(['حركة المخزون حسب النوع', 'العدد', 'الكمية', 'القيمة']));
    for (final m in report.stockMovements) {
      buffer.write(_toCsvLine([
        m.arabicLabel,
        m.count,
        m.totalQuantity.toDisplayString(),
        m.totalValue.formatted,
      ]));
    }
    buffer.write(_toCsvLine([]));

    buffer.write(_toCsvLine(['الحسابات والخزائن', 'النوع', 'الرصيد']));
    for (final acc in report.accounts) {
      buffer.write(_toCsvLine([acc.name, acc.arabicType, acc.balance.formatted]));
    }
    buffer.write(_toCsvLine([]));

    buffer.write(_toCsvLine(['حالة الشيكات', 'العدد', 'الإجمالي']));
    for (final ch in report.cheques) {
      buffer.write(_toCsvLine([ch.arabicStatus, ch.count, ch.totalAmount.formatted]));
    }
    return buffer.toString();
  }
}
