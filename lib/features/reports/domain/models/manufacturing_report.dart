import 'package:equatable/equatable.dart';

import '../../../../core/money/currency.dart';
import '../../../../core/money/money.dart';
import '../../../../core/quantity/quantity.dart';
import '../../../manufacturing/domain/models/work_order.dart';

class ManufacturingOrderReportItem extends Equatable {
  const ManufacturingOrderReportItem({
    required this.orderId,
    required this.orderNumber,
    required this.outputProductName,
    required this.unitSymbol,
    required this.status,
    required this.plannedQuantity,
    required this.producedQuantity,
    required this.scrapQuantity,
    required this.materialCost,
    required this.overheadCost,
    required this.totalCost,
    required this.unitCost,
    required this.createdAt,
    this.completedAt,
  });

  final String orderId;
  final String orderNumber;
  final String outputProductName;
  final String unitSymbol;
  final WorkOrderStatus status;
  final Quantity plannedQuantity;
  final Quantity producedQuantity;
  final Quantity scrapQuantity;
  final Money materialCost;
  final Money overheadCost;
  final Money totalCost;
  final Money unitCost;
  final DateTime createdAt;
  final DateTime? completedAt;

  double get yieldPercent {
    final totalRaw = producedQuantity.rawValue + scrapQuantity.rawValue;
    if (totalRaw <= 0) return 0;
    return (producedQuantity.rawValue * 100.0) / totalRaw;
  }

  @override
  List<Object?> get props => [
    orderId,
    orderNumber,
    outputProductName,
    unitSymbol,
    status,
    plannedQuantity,
    producedQuantity,
    scrapQuantity,
    materialCost,
    overheadCost,
    totalCost,
    unitCost,
    createdAt,
    completedAt,
  ];
}

class ManufacturingMaterialUsageItem extends Equatable {
  const ManufacturingMaterialUsageItem({
    required this.materialProductId,
    required this.materialProductName,
    required this.unitSymbol,
    required this.netConsumedQuantity,
    required this.totalCost,
  });

  final String materialProductId;
  final String materialProductName;
  final String unitSymbol;
  final Quantity netConsumedQuantity;
  final Money totalCost;

  @override
  List<Object?> get props => [
    materialProductId,
    materialProductName,
    unitSymbol,
    netConsumedQuantity,
    totalCost,
  ];
}

class ManufacturingOverheadBreakdownItem extends Equatable {
  const ManufacturingOverheadBreakdownItem({
    required this.costType,
    required this.count,
    required this.totalAmount,
  });

  final WorkOrderCostType costType;
  final int count;
  final Money totalAmount;

  @override
  List<Object?> get props => [costType, count, totalAmount];
}

class ManufacturingReport extends Equatable {
  const ManufacturingReport({
    required this.startDate,
    required this.endDate,
    this.businessTimeZoneId,
    required this.currency,
    required this.totalOrdersCount,
    required this.draftOrdersCount,
    required this.inProgressOrdersCount,
    required this.completedOrdersCount,
    required this.cancelledOrdersCount,
    required this.totalMaterialCost,
    required this.totalOverheadCost,
    required this.totalProductionCost,
    required this.wipInventoryValue,
    required this.ordersWithScrapCount,
    required this.overallYieldPercent,
    required this.orders,
    required this.topMaterialsConsumed,
    required this.overheadBreakdown,
  });

  factory ManufacturingReport.empty({
    required DateTime startDate,
    required DateTime endDate,
    String? businessTimeZoneId,
    Currency currency = Currency.egp,
    Money? wipInventoryValue,
  }) => ManufacturingReport(
    startDate: startDate,
    endDate: endDate,
    businessTimeZoneId: businessTimeZoneId,
    currency: currency,
    totalOrdersCount: 0,
    draftOrdersCount: 0,
    inProgressOrdersCount: 0,
    completedOrdersCount: 0,
    cancelledOrdersCount: 0,
    totalMaterialCost: Money.zero(currency: currency),
    totalOverheadCost: Money.zero(currency: currency),
    totalProductionCost: Money.zero(currency: currency),
    wipInventoryValue: wipInventoryValue ?? Money.zero(currency: currency),
    ordersWithScrapCount: 0,
    overallYieldPercent: 0,
    orders: const [],
    topMaterialsConsumed: const [],
    overheadBreakdown: const [],
  );

  final DateTime startDate;
  final DateTime endDate;
  final String? businessTimeZoneId;
  final Currency currency;
  final int totalOrdersCount;
  final int draftOrdersCount;
  final int inProgressOrdersCount;
  final int completedOrdersCount;
  final int cancelledOrdersCount;
  final Money totalMaterialCost;
  final Money totalOverheadCost;
  final Money totalProductionCost;
  final Money wipInventoryValue;
  final int ordersWithScrapCount;
  final double overallYieldPercent;
  final List<ManufacturingOrderReportItem> orders;
  final List<ManufacturingMaterialUsageItem> topMaterialsConsumed;
  final List<ManufacturingOverheadBreakdownItem> overheadBreakdown;

  @override
  List<Object?> get props => [
    startDate,
    endDate,
    businessTimeZoneId,
    currency,
    totalOrdersCount,
    draftOrdersCount,
    inProgressOrdersCount,
    completedOrdersCount,
    cancelledOrdersCount,
    totalMaterialCost,
    totalOverheadCost,
    totalProductionCost,
    wipInventoryValue,
    ordersWithScrapCount,
    overallYieldPercent,
    orders,
    topMaterialsConsumed,
    overheadBreakdown,
  ];
}
