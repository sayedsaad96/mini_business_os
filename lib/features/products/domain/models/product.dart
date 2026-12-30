import 'package:equatable/equatable.dart';
import '../../../../core/money/money.dart';
import '../../../../core/quantity/quantity.dart';
import 'product_item_type.dart';
import 'product_packaging_unit.dart';
import 'unit.dart';

class Product extends Equatable {
  final String id;
  final String merchantId;
  final String? branchId;
  final String name;
  final String? sku;
  final String? barcode;
  final String? categoryId;
  final String? categoryName;
  final Unit baseUnit;
  final List<ProductPackagingUnit> packagingUnits;
  final Money defaultSellingPrice;
  final Money purchaseCost;
  final Money? minSellingPrice;
  final bool trackStock;
  final bool isTaxable;
  final bool isActive;
  final ProductItemType itemType;
  final bool isSellable;
  final Quantity? reorderLevel;
  final DateTime? createdAt;
  final DateTime? updatedAt;

  const Product({
    required this.id,
    required this.merchantId,
    this.branchId,
    required this.name,
    this.sku,
    this.barcode,
    this.categoryId,
    this.categoryName,
    required this.baseUnit,
    this.packagingUnits = const [],
    required this.defaultSellingPrice,
    required this.purchaseCost,
    this.minSellingPrice,
    this.trackStock = true,
    this.isTaxable = true,
    this.isActive = true,
    this.itemType = ProductItemType.finishedGood,
    this.isSellable = true,
    this.reorderLevel,
    this.createdAt,
    this.updatedAt,
  });

  Product copyWith({
    String? id,
    String? merchantId,
    String? branchId,
    String? name,
    String? sku,
    String? barcode,
    String? categoryId,
    String? categoryName,
    Unit? baseUnit,
    List<ProductPackagingUnit>? packagingUnits,
    Money? defaultSellingPrice,
    Money? purchaseCost,
    Money? minSellingPrice,
    bool? trackStock,
    bool? isTaxable,
    bool? isActive,
    ProductItemType? itemType,
    bool? isSellable,
    Quantity? reorderLevel,
    bool clearReorderLevel = false,
    DateTime? createdAt,
    DateTime? updatedAt,
  }) {
    return Product(
      id: id ?? this.id,
      merchantId: merchantId ?? this.merchantId,
      branchId: branchId ?? this.branchId,
      name: name ?? this.name,
      sku: sku ?? this.sku,
      barcode: barcode ?? this.barcode,
      categoryId: categoryId ?? this.categoryId,
      categoryName: categoryName ?? this.categoryName,
      baseUnit: baseUnit ?? this.baseUnit,
      packagingUnits: packagingUnits ?? this.packagingUnits,
      defaultSellingPrice: defaultSellingPrice ?? this.defaultSellingPrice,
      purchaseCost: purchaseCost ?? this.purchaseCost,
      minSellingPrice: minSellingPrice ?? this.minSellingPrice,
      trackStock: trackStock ?? this.trackStock,
      isTaxable: isTaxable ?? this.isTaxable,
      isActive: isActive ?? this.isActive,
      itemType: itemType ?? this.itemType,
      isSellable: isSellable ?? this.isSellable,
      reorderLevel: clearReorderLevel ? null : (reorderLevel ?? this.reorderLevel),
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }

  @override
  List<Object?> get props => [
        id,
        merchantId,
        branchId,
        name,
        sku,
        barcode,
        categoryId,
        categoryName,
        baseUnit,
        packagingUnits,
        defaultSellingPrice,
        purchaseCost,
        minSellingPrice,
        trackStock,
        isTaxable,
        isActive,
        itemType,
        isSellable,
        reorderLevel,
      ];
}
