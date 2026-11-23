import 'package:equatable/equatable.dart';
import '../../../../core/money/money.dart';
import '../../../../core/quantity/quantity.dart';

class ProductSalesItem extends Equatable {
  final String productId;
  final String productName;
  final String unitName;
  final Quantity quantitySold;
  final Money totalRevenue;
  final Money estimatedCost;
  final Money estimatedProfit;

  const ProductSalesItem({
    required this.productId,
    required this.productName,
    required this.unitName,
    required this.quantitySold,
    required this.totalRevenue,
    required this.estimatedCost,
    required this.estimatedProfit,
  });

  @override
  List<Object?> get props => [
        productId,
        productName,
        unitName,
        quantitySold,
        totalRevenue,
        estimatedCost,
        estimatedProfit,
      ];
}

class CategorySalesItem extends Equatable {
  final String categoryId;
  final String categoryName;
  final Money totalRevenue;
  final int itemsCount;

  const CategorySalesItem({
    required this.categoryId,
    required this.categoryName,
    required this.totalRevenue,
    required this.itemsCount,
  });

  @override
  List<Object?> get props => [categoryId, categoryName, totalRevenue, itemsCount];
}

class StaffSalesPerformance extends Equatable {
  final String staffUserId;
  final String staffName;
  final int invoicesCount;
  final Money totalRevenue;

  const StaffSalesPerformance({
    required this.staffUserId,
    required this.staffName,
    required this.invoicesCount,
    required this.totalRevenue,
  });

  @override
  List<Object?> get props => [staffUserId, staffName, invoicesCount, totalRevenue];
}

class SalesReport extends Equatable {
  final DateTime startDate;
  final DateTime endDate;
  final String? businessTimeZoneId;
  final Money grossSales;
  final Money netSales;
  final Money netTax;
  final Money totalDiscounts;
  final Money salePriceCredits;
  final Money totalRefunds;
  final int invoicesCount;
  final Money averageInvoiceValue;
  final List<ProductSalesItem> topProducts;
  final List<CategorySalesItem> salesByCategory;
  final List<StaffSalesPerformance> salesByStaff;
  final Map<String, Money> paymentBreakdown;

  const SalesReport({
    required this.startDate,
    required this.endDate,
    this.businessTimeZoneId,
    required this.grossSales,
    required this.netSales,
    this.netTax = const Money(0),
    required this.totalDiscounts,
    this.salePriceCredits = const Money(0),
    required this.totalRefunds,
    required this.invoicesCount,
    required this.averageInvoiceValue,
    required this.topProducts,
    required this.salesByCategory,
    required this.salesByStaff,
    required this.paymentBreakdown,
  });

  factory SalesReport.empty({
    required DateTime startDate,
    required DateTime endDate,
  }) {
    return SalesReport(
      startDate: startDate,
      endDate: endDate,
      grossSales: Money.zero(),
      netSales: Money.zero(),
      totalDiscounts: Money.zero(),
      totalRefunds: Money.zero(),
      invoicesCount: 0,
      averageInvoiceValue: Money.zero(),
      topProducts: const [],
      salesByCategory: const [],
      salesByStaff: const [],
      paymentBreakdown: const {},
    );
  }

  @override
  List<Object?> get props => [
        startDate,
        endDate,
        businessTimeZoneId,
        grossSales,
        netSales,
        netTax,
        totalDiscounts,
        salePriceCredits,
        totalRefunds,
        invoicesCount,
        averageInvoiceValue,
        topProducts,
        salesByCategory,
        salesByStaff,
        paymentBreakdown,
      ];
}
