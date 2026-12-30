import 'package:equatable/equatable.dart';

import '../../../../core/money/money.dart';
import '../../../../core/quantity/quantity.dart';

enum WorkOrderStatus {
  draft('draft', 'مسودة', 'Draft'),
  inProgress('in_progress', 'قيد التشغيل', 'In Progress'),
  completed('completed', 'مكتمل', 'Completed'),
  cancelled('cancelled', 'ملغي', 'Cancelled');

  const WorkOrderStatus(this.dbValue, this.nameArabic, this.nameEnglish);

  final String dbValue;
  final String nameArabic;
  final String nameEnglish;

  String localizedName(bool isEnglish) => isEnglish ? nameEnglish : nameArabic;

  static WorkOrderStatus fromDb(String? value) =>
      WorkOrderStatus.values.firstWhere(
        (s) => s.dbValue == value,
        orElse: () => WorkOrderStatus.draft,
      );
}

enum WorkOrderCostType {
  labor('labor', 'عمالة مباشرة', 'Direct Labor'),
  utilities('utilities', 'كهرباء وطاقة', 'Utilities & Power'),
  subcontracting('subcontracting', 'تشغيل لدى الغير', 'Subcontracting'),
  maintenance('maintenance', 'صيانة ماكينات', 'Equipment Maintenance'),
  other('other', 'مصاريف صناعية أخرى', 'Other Manufacturing Overhead');

  const WorkOrderCostType(this.dbValue, this.nameArabic, this.nameEnglish);

  final String dbValue;
  final String nameArabic;
  final String nameEnglish;

  String localizedName(bool isEnglish) => isEnglish ? nameEnglish : nameArabic;

  static WorkOrderCostType fromDb(String? value) =>
      WorkOrderCostType.values.firstWhere(
        (t) => t.dbValue == value,
        orElse: () => WorkOrderCostType.other,
      );
}

class WorkOrderMaterialDraft {
  const WorkOrderMaterialDraft({
    required this.materialProductId,
    required this.unitId,
    required this.plannedQuantity,
    this.warehouseId,
  });

  final String materialProductId;
  final String unitId;
  final Quantity plannedQuantity;
  final String? warehouseId;
}

class WorkOrderMaterial extends Equatable {
  const WorkOrderMaterial({
    required this.id,
    required this.orderId,
    required this.materialProductId,
    this.materialProductName,
    required this.unitId,
    this.unitSymbol,
    this.warehouseId,
    required this.plannedQuantity,
    required this.issuedQuantity,
    required this.returnedQuantity,
    required this.unitCostSnapshot,
    required this.totalCost,
    this.availableStock,
    required this.createdAt,
  });

  final String id;
  final String orderId;
  final String materialProductId;
  final String? materialProductName;
  final String unitId;
  final String? unitSymbol;
  final String? warehouseId;
  final Quantity plannedQuantity;
  final Quantity issuedQuantity;
  final Quantity returnedQuantity;
  final Money unitCostSnapshot;
  final Money totalCost;
  final Quantity? availableStock;
  final DateTime createdAt;

  Quantity get netIssuedQuantity {
    final raw = issuedQuantity.rawValue - returnedQuantity.rawValue;
    return Quantity(raw > 0 ? raw : 0, scale: issuedQuantity.scale);
  }

  Quantity get remainingToIssue {
    final raw = plannedQuantity.rawValue - netIssuedQuantity.rawValue;
    return Quantity(raw > 0 ? raw : 0, scale: plannedQuantity.scale);
  }

  Quantity get shortageQuantity {
    final stock = availableStock;
    if (stock == null) return Quantity.zero(scale: plannedQuantity.scale);
    final need = remainingToIssue.rawValue - stock.rawValue;
    return Quantity(need > 0 ? need : 0, scale: plannedQuantity.scale);
  }

  @override
  List<Object?> get props => [
    id,
    orderId,
    materialProductId,
    materialProductName,
    unitId,
    unitSymbol,
    warehouseId,
    plannedQuantity,
    issuedQuantity,
    returnedQuantity,
    unitCostSnapshot,
    totalCost,
    availableStock,
    createdAt,
  ];
}

class WorkOrderCost extends Equatable {
  const WorkOrderCost({
    required this.id,
    required this.orderId,
    required this.costType,
    required this.description,
    required this.amount,
    this.moneyAccountId,
    this.expenseId,
    this.createdByUserId,
    required this.createdAt,
  });

  final String id;
  final String orderId;
  final WorkOrderCostType costType;
  final String description;
  final Money amount;
  final String? moneyAccountId;
  final String? expenseId;
  final String? createdByUserId;
  final DateTime createdAt;

  @override
  List<Object?> get props => [
    id,
    orderId,
    costType,
    description,
    amount,
    moneyAccountId,
    expenseId,
    createdByUserId,
    createdAt,
  ];
}

class WorkOrder extends Equatable {
  const WorkOrder({
    required this.id,
    required this.merchantId,
    required this.branchId,
    required this.orderNumber,
    this.bomId,
    this.bomName,
    required this.outputProductId,
    this.outputProductName,
    required this.outputUnitId,
    this.outputUnitSymbol,
    this.sourceWarehouseId,
    this.sourceWarehouseName,
    this.targetWarehouseId,
    this.targetWarehouseName,
    required this.plannedQuantity,
    required this.producedQuantity,
    required this.scrapQuantity,
    required this.status,
    required this.materialCost,
    required this.overheadCost,
    required this.totalCost,
    required this.unitCost,
    this.batchCode,
    this.expiryDate,
    this.startedAt,
    this.completedAt,
    this.notes,
    this.createdByUserId,
    required this.createdAt,
    required this.updatedAt,
    this.materials = const [],
    this.costs = const [],
  });

  final String id;
  final String merchantId;
  final String branchId;
  final String orderNumber;
  final String? bomId;
  final String? bomName;
  final String outputProductId;
  final String? outputProductName;
  final String outputUnitId;
  final String? outputUnitSymbol;
  final String? sourceWarehouseId;
  final String? sourceWarehouseName;
  final String? targetWarehouseId;
  final String? targetWarehouseName;
  final Quantity plannedQuantity;
  final Quantity producedQuantity;
  final Quantity scrapQuantity;
  final WorkOrderStatus status;
  final Money materialCost;
  final Money overheadCost;
  final Money totalCost;
  final Money unitCost;
  final String? batchCode;
  final DateTime? expiryDate;
  final DateTime? startedAt;
  final DateTime? completedAt;
  final String? notes;
  final String? createdByUserId;
  final DateTime createdAt;
  final DateTime updatedAt;
  final List<WorkOrderMaterial> materials;
  final List<WorkOrderCost> costs;

  bool get isDraft => status == WorkOrderStatus.draft;
  bool get isInProgress => status == WorkOrderStatus.inProgress;
  bool get isCompleted => status == WorkOrderStatus.completed;
  bool get isCancelled => status == WorkOrderStatus.cancelled;
  bool get isOpen => isDraft || isInProgress;
  bool get hasShortages => materials.any((m) => m.shortageQuantity.isPositive);

  @override
  List<Object?> get props => [
    id,
    merchantId,
    branchId,
    orderNumber,
    bomId,
    bomName,
    outputProductId,
    outputProductName,
    outputUnitId,
    outputUnitSymbol,
    sourceWarehouseId,
    sourceWarehouseName,
    targetWarehouseId,
    targetWarehouseName,
    plannedQuantity,
    producedQuantity,
    scrapQuantity,
    status,
    materialCost,
    overheadCost,
    totalCost,
    unitCost,
    batchCode,
    expiryDate,
    startedAt,
    completedAt,
    notes,
    createdByUserId,
    createdAt,
    updatedAt,
    materials,
    costs,
  ];
}
