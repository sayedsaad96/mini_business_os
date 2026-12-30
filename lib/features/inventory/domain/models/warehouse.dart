import 'package:equatable/equatable.dart';

import '../../../../core/quantity/quantity.dart';

enum WarehouseType {
  general('general', 'مخزن عام', 'General Warehouse'),
  rawMaterials('raw_materials', 'مخزن خامات', 'Raw Materials'),
  wip('wip', 'تحت التشغيل', 'Work in Progress'),
  finishedGoods('finished_goods', 'منتج تام', 'Finished Goods'),
  scrap('scrap', 'مخزن هالك', 'Scrap / Rejects');

  const WarehouseType(this.dbValue, this.nameArabic, this.nameEnglish);

  final String dbValue;
  final String nameArabic;
  final String nameEnglish;

  String localizedName(bool isEnglish) => isEnglish ? nameEnglish : nameArabic;

  static WarehouseType fromDb(String? value) =>
      WarehouseType.values.firstWhere(
        (type) => type.dbValue == value,
        orElse: () => WarehouseType.general,
      );
}

class Warehouse extends Equatable {
  const Warehouse({
    required this.id,
    required this.merchantId,
    required this.branchId,
    required this.name,
    this.code,
    this.warehouseType = WarehouseType.general,
    this.isDefault = false,
    this.isActive = true,
    this.createdAt,
    this.updatedAt,
  });

  final String id;
  final String merchantId;
  final String branchId;
  final String name;
  final String? code;
  final WarehouseType warehouseType;
  final bool isDefault;
  final bool isActive;
  final DateTime? createdAt;
  final DateTime? updatedAt;

  Warehouse copyWith({
    String? id,
    String? merchantId,
    String? branchId,
    String? name,
    String? code,
    WarehouseType? warehouseType,
    bool? isDefault,
    bool? isActive,
    DateTime? createdAt,
    DateTime? updatedAt,
  }) => Warehouse(
    id: id ?? this.id,
    merchantId: merchantId ?? this.merchantId,
    branchId: branchId ?? this.branchId,
    name: name ?? this.name,
    code: code ?? this.code,
    warehouseType: warehouseType ?? this.warehouseType,
    isDefault: isDefault ?? this.isDefault,
    isActive: isActive ?? this.isActive,
    createdAt: createdAt ?? this.createdAt,
    updatedAt: updatedAt ?? this.updatedAt,
  );

  @override
  List<Object?> get props => [
    id,
    merchantId,
    branchId,
    name,
    code,
    warehouseType,
    isDefault,
    isActive,
  ];
}

class WarehouseStockItem extends Equatable {
  const WarehouseStockItem({
    required this.id,
    required this.merchantId,
    required this.branchId,
    required this.warehouseId,
    required this.warehouseName,
    required this.productId,
    required this.productName,
    required this.unitSymbol,
    required this.currentQuantity,
    required this.updatedAt,
  });

  final String id;
  final String merchantId;
  final String branchId;
  final String warehouseId;
  final String warehouseName;
  final String productId;
  final String productName;
  final String unitSymbol;
  final Quantity currentQuantity;
  final DateTime updatedAt;

  @override
  List<Object?> get props => [
    id,
    merchantId,
    branchId,
    warehouseId,
    warehouseName,
    productId,
    productName,
    unitSymbol,
    currentQuantity,
    updatedAt,
  ];
}

class WarehouseTransfer extends Equatable {
  const WarehouseTransfer({
    required this.id,
    required this.merchantId,
    required this.branchId,
    required this.transferNumber,
    required this.fromWarehouseId,
    required this.fromWarehouseName,
    required this.toWarehouseId,
    required this.toWarehouseName,
    required this.productId,
    required this.productName,
    required this.unitSymbol,
    required this.quantity,
    this.notes,
    this.createdByUserId,
    required this.createdAt,
  });

  final String id;
  final String merchantId;
  final String branchId;
  final String transferNumber;
  final String fromWarehouseId;
  final String fromWarehouseName;
  final String toWarehouseId;
  final String toWarehouseName;
  final String productId;
  final String productName;
  final String unitSymbol;
  final Quantity quantity;
  final String? notes;
  final String? createdByUserId;
  final DateTime createdAt;

  @override
  List<Object?> get props => [
    id,
    merchantId,
    branchId,
    transferNumber,
    fromWarehouseId,
    fromWarehouseName,
    toWarehouseId,
    toWarehouseName,
    productId,
    productName,
    unitSymbol,
    quantity,
    notes,
    createdByUserId,
    createdAt,
  ];
}
